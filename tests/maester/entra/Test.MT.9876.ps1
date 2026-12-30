function Test-MtContinuousAccessEvaluation {
    <#
    .SYNOPSIS
    Conditional Access policies should not turn off continuous access evaluation.

    .DESCRIPTION
    Checks enabled Conditional Access policies and policy plan rules for a session control that
    disables continuous access evaluation. Identifies targeted exceptions for review.

    .EXAMPLE
    Invoke-MtTest -Id MT.9876

    .LINK
    https://maester.dev/docs/tests/MT.9876
    #>
    [MaesterTest(
        Id                 = 'MT.9876',
        Title              = 'Conditional Access policies should not turn off continuous access evaluation.',
        Product            = 'entra',
        Feature            = 'conditional-access',
        Area               = 'access-control',
        ResourceType       = 'ConditionalAccessPolicy',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1550.001',
        Service            = 'Graph',
        License            = 'AAD_PREMIUM',
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $policies = @(Get-MtConditionalAccessPolicy -ErrorAction Stop)
    } catch {
        if ($_.Exception.Response.StatusCode -notin 401, 403) { throw }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $details = [System.Collections.Generic.List[string]]::new()
    $failed = $false
    $review = $false
    foreach ($policy in $policies) {
        if ($policy.state -ne 'enabled') { continue }
        $cae = $policy.sessionControls.continuousAccessEvaluation
        if ($null -eq $cae -or $cae.mode -eq 'strictEnforcement') { continue }

        $name = Get-GraphObjectMarkdown -GraphObjects $policy -GraphObjectType ConditionalAccess -AsPlainTextLink
        if ($cae.mode -eq 'strictLocation') {
            $details.Add("$name uses strict location enforcement (strictLocation). CAE stays on.")
            continue
        }
        if ($cae.mode -ne 'disabled') {
            $details.Add("Check the CAE setting in $name. Graph did not return a recognized mode.")
            $review = $true
            continue
        }

        # Microsoft requires All resources and no conditions for Disable to take effect.
        $conditions = $policy.conditions
        $apps = $conditions.applications
        $allResources = $apps.includeApplications -contains 'All' -and
            -not ($apps.excludeApplications -or $apps.applicationFilter -or
                $apps.includeUserActions -or $apps.includeAuthenticationContextClassReferences)
        $conditional = ($conditions.clientAppTypes -and $conditions.clientAppTypes -notcontains 'all') -or
            $conditions.platforms -or $conditions.locations -or $conditions.devices -or $conditions.deviceStates -or
            $conditions.signInRiskLevels -or $conditions.userRiskLevels -or $conditions.insiderRiskLevels -or
            $conditions.servicePrincipalRiskLevels -or $conditions.agentIdRiskLevels -or
            ($conditions.authenticationFlows.transferMethods -and $conditions.authenticationFlows.transferMethods -ne 'none') -or
            $conditions.clientApplications

        if (-not $allResources -or $conditional) {
            $details.Add("$name disables CAE only for some resources or under conditions. Microsoft says this works only with all resources and no conditions, so check what the policy really does.")
            $review = $true
        } elseif ($conditions.users.includeUsers -notcontains 'All') {
            $details.Add("$name turns off CAE for selected users. Confirm that this exception is intentional.")
            $review = $true
        } else {
            # Migration from the preview could exclude the users who already had CAE.
            $details.Add("$name covers all users and all resources. Anyone it excludes isn't affected.")
            $failed = $true
        }
    }

    if ((Get-MtSession).CaPlanReadWarning) {
        $details.Add('Maester could not read Conditional Access policy plans. Review their rules separately.')
        $review = $true
    }
    $list = if ($details.Count) { "`n`n- " + ($details -join "`n- ") }
    if ($failed) {
        Add-MtTestResultDetail -Result ("Continuous access evaluation (CAE) is turned off. When an account is disabled or its password is reset, open sessions can keep working until the access token expires, usually after about an hour." + $list)
        return $false
    }
    if ($review) {
        Add-MtTestResultDetail -Result ("Review the continuous access evaluation (CAE) settings." + $list) -Investigate
        return $null
    }
    Add-MtTestResultDetail -Result ("Well done. No enabled Conditional Access policy turns off continuous access evaluation (CAE)." + $list)
    return $true
}
