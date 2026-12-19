function Test-MtAsdMfaAllUsers {
    <#
    .SYNOPSIS
    Checks that an enabled Conditional Access policy requires multi-factor authentication for all users on all resources.

    .DESCRIPTION
    ISM-1504 (Essential Eight, Multi-factor authentication, Maturity Level One) asks that multi-factor
    authentication is used to authenticate human users to their organisation's online services that process,
    store or communicate their organisation's sensitive data. ASD defines the factors that count but not how the
    policy is built: an enabled Conditional Access policy for all users and all resources that requires MFA or an
    authentication strength. This was the check of CIS.M365.5.2.2.2 up to CIS v7.0.0; CIS v8.0.0 replaced that
    control with stricter MFA strength requirements that ASD does not ask for, so the check lives here now.

    .EXAMPLE
    Test-MtAsdMfaAllUsers

    Returns true when a policy requires MFA for all users on all resources.

    .LINK
    https://maester.dev/docs/tests/ASD.ISM-1504
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'All users is the name of the Conditional Access scope.')]
    [MaesterTest(
        Id = 'ASD.ISM-1504',
        Title = 'Multi-factor authentication is used to authenticate human users to their organisation''s online services.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1110'),
        Control = ('essential-eight:ISM-1504', 'nist-800-53-r5:IA-2(2)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    $rightsManagementServiceId = '00000012-0000-0000-c000-000000000000'

    $candidates = @($policies | Where-Object { (@($_.grantControls.builtInControls) -contains 'mfa' -or $_.grantControls.authenticationStrength.id) -and (@($_.conditions.signInRiskLevels | Where-Object { $_ }).Count -eq 0 -and @($_.conditions.userRiskLevels | Where-Object { $_ }).Count -eq 0) })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        # Excluded application IDs and an application filter in exclude mode, which also leaves resources out.
        $excludedApplications = @(Get-MtCisConditionalAccessExcludedApplication -Policy $policy)
        $disallowedExcludedApplications = @($excludedApplications | Where-Object { $_ -ne $rightsManagementServiceId })
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'No excluded applications' = $disallowedExcludedApplications.Count -eq 0
            'MFA required' = [bool](@($policy.grantControls.builtInControls) -contains 'mfa' -or $policy.grantControls.authenticationStrength.id)
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        $excludedApplicationsText = if ($excludedApplications.Count -gt 0) {
            @($excludedApplications | ForEach-Object {
                    if ($_ -eq $rightsManagementServiceId) { "Microsoft Rights Management Services ($($_))" } else { $_ }
                }) -join ', '
        } else {
            'None'
        }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; ExcludedApplications = $excludedApplicationsText; Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $testResult = @($report | Where-Object { $_.Pass }).Count -gt 0
    $passText = 'An enabled Conditional Access policy requires multifactor authentication for all users and all cloud apps; Microsoft Rights Management Services is the only permitted application exclusion.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that requires multifactor authentication was found.' } else { 'No enabled Conditional Access policy requires multifactor authentication for all users and all cloud apps.' }

    $resultMd = "| Policy | State | Excluded applications | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $($row.ExcludedApplications) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $(if ($row.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
