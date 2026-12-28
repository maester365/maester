function Test-MtAppManagementMultitenantRestriction {
    <#
    .SYNOPSIS
    Checks that the tenant's app management policy restricts creating or promoting multitenant applications.

    .DESCRIPTION
    Reads the tenant default app management policy (GET beta/policies/defaultAppManagementPolicy) and its audience
    restrictions (applicationRestrictions.audiences). Multitenant applications (signInAudience set to
    AzureADMultipleOrgs or AzureADandPersonalMicrosoftAccount) are typically only needed by ISVs and organizations
    that publish cross-tenant applications. Leaving multitenant app creation unrestricted allows any user with app
    registration or owner permissions to create or promote an application to multitenant, expanding the attack
    surface for illicit consent grants, token theft, or unintended external exposure.

    The check passes when the tenant default app management policy is enabled and the multitenant audience
    restriction (applicationRestrictions.audiences.azureAdMultipleOrgs) is enforced (state enabled, not report
    mode). Organizations that need specific developers or teams to create multitenant apps can keep the tenant
    restriction enforced and exempt approved callers through custom security attributes (excludeActors).

    The result also lists the personal Microsoft account audience restriction (personalMicrosoftAccount) for
    visibility, any creation-date scope that leaves older apps out, caller exclusions, and any enabled custom app
    management policies that weaken the multitenant restriction for specific applications.

    .EXAMPLE
    Test-MtAppManagementMultitenantRestriction

    Returns true when the tenant default app management policy enforces the multitenant application restriction.

    .LINK
    https://maester.dev/docs/tests/MT.1317
    #>
    [MaesterTest(
        Id = 'MT.1317',
        Title = 'App management policy should restrict creation of multitenant applications to approved users.',
        Product = 'entra',
        Feature = 'applications',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1098.001', 'T1528'),
        Control = 'nist-800-53-r5:CM-7',
        Service = 'Graph',
        Permission = 'Graph:Scope:Policy.Read.All',
        Author = 'igcasagra'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Audience restrictions are returned by the beta endpoint.
    # Without -IncludeUnknownEnumMembers, Microsoft Graph returns report mode (audit) as unknownFutureValue.
    $Policy = Invoke-MtGraphRequest -RelativeUri 'policies/defaultAppManagementPolicy' -ApiVersion beta -IncludeUnknownEnumMembers
    $CustomPolicies = @(Invoke-MtGraphRequest -RelativeUri 'policies/appManagementPolicies' -ApiVersion beta -IncludeUnknownEnumMembers)

    $EntraPortalUrl = $__MtSession.AdminPortalUrl.Entra
    $PolicyPortalLink = "$($EntraPortalUrl)#view/Microsoft_AAD_RegisteredApps/AppPolicies.ReactView"
    $PolicyEnabled = $Policy.isEnabled -eq $true
    $Audiences = if ($Policy -and $Policy.applicationRestrictions) { $Policy.applicationRestrictions.audiences } else { $null }
    $Multitenant = if ($Audiences) { $Audiences.azureAdMultipleOrgs } else { $null }
    $PersonalAccount = if ($Audiences) { $Audiences.personalMicrosoftAccount } else { $null }

    $GetMode = {
        param([object] $Restriction)
        switch ("$($Restriction.state)") {
            'enabled' { 'Enforced' }
            'audit' { 'Report only' }
            default { 'Off' }
        }
    }
    $FormatList = {
        param([object[]] $Values)
        $List = @($Values | Where-Object { $_ } | ForEach-Object { '`' + ("$_" -replace '[`\r\n]', '' -replace '\|', '\|') + '`' })
        if ($List.Count -eq 0) {
            return 'none'
        }
        return $List -join ', '
    }

    $Problems = [System.Collections.Generic.List[string]]::new()
    $Notes = [System.Collections.Generic.List[string]]::new()

    if (-not $PolicyEnabled) {
        $Problems.Add('The tenant default app management policy is turned off, so none of its restrictions are evaluated.')
    }

    $MultitenantState = "$($Multitenant.state)"
    if ($MultitenantState -ne 'enabled') {
        if ($MultitenantState -eq 'audit') {
            $Problems.Add('**Block multitenant apps** (`azureAdMultipleOrgs`) is in report mode, so it logs but does not block creating or promoting multitenant applications.')
        } else {
            $Problems.Add('**Block multitenant apps** (`azureAdMultipleOrgs`) is off.')
        }
    }

    # Creation-date scope and approved-caller exemptions
    if ((& $GetMode $Multitenant) -ne 'Off') {
        $After = $Multitenant.restrictForAppsCreatedAfterDateTime
        if ($After) {
            $AfterDate = [datetime]::MinValue
            if ([datetime]::TryParse("$After", [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref] $AfterDate) -and $AfterDate.Year -gt 1) {
                $Notes.Add("**Block multitenant apps** only applies to apps created after $($AfterDate.ToString('yyyy-MM-dd')). Older applications can still be promoted to multitenant.")
            }
        }
        $Actors = @($Multitenant.excludeActors.customSecurityAttributes | Where-Object { $_ })
        if ($Actors.Count -gt 0) {
            $ActorText = @($Actors | ForEach-Object { "$($_.id) $($_.operator) $($_.value)" })
            $Notes.Add('**Block multitenant apps** exempts approved callers matching the custom security attribute ' + (& $FormatList $ActorText) + '.')
        }
    }

    # Custom app management policies assigned to specific applications replace the tenant default for those apps.
    $Overrides = [System.Collections.Generic.List[string]]::new()
    foreach ($Custom in $CustomPolicies) {
        if ($Custom.isEnabled -ne $true) {
            continue
        }
        $CustomAudience = $Custom.restrictions.applicationRestrictions.audiences.azureAdMultipleOrgs
        if (-not $CustomAudience) {
            continue
        }
        $CustomState = "$($CustomAudience.state)"
        if ($CustomState -in 'disabled', 'audit') {
            $Overrides.Add("$(Get-MtSafeMarkdown $Custom.displayName): azureAdMultipleOrgs ($CustomState)")
        }
    }
    if ($Overrides.Count -gt 0) {
        $Notes.Add("$($Overrides.Count) custom app management policy(ies) turn the multitenant restriction off or into report mode for assigned applications: " + ($Overrides -join '; ') + '.')
    }

    $PolicyStatusText = if ($PolicyEnabled) { 'Enabled' } else { 'Disabled' }
    $Table = "`n`n| Setting | Mode |`n| --- | --- |"
    $Table += "`n| Tenant default app management policy | $PolicyStatusText |"
    $Table += "`n| Block multitenant apps (``azureAdMultipleOrgs``) | $(& $GetMode $Multitenant) |"
    $Table += "`n| Block personal Microsoft account apps (``personalMicrosoftAccount``) | $(& $GetMode $PersonalAccount) |"

    $NoteText = ''
    if ($Notes.Count -gt 0) {
        $NoteText = "`n`n**Review:**`n`n" + (($Notes | ForEach-Object { "- $_" }) -join "`n")
    }

    if ($Problems.Count -eq 0) {
        Add-MtTestResultDetail -Result ("Well done. Your tenant's app management policy restricts creating or promoting multitenant applications." + $Table + $NoteText)
        return $true
    }

    $Result = "Your tenant's app management policy does not enforce restrictions on multitenant application creation. Fix it in [Application policies]($PolicyPortalLink):`n`n" +
        (($Problems | ForEach-Object { "- $_" }) -join "`n") + $Table + $NoteText
    Add-MtTestResultDetail -Result $Result
    return $false
}
