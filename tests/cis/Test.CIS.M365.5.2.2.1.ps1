function Test-MtCisMfaStrengthForEveryUser {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires a built-in MFA authentication strength for all users.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy applies to all users and all resources, with no
        application excluded and no condition that narrows it, and requires one of the built-in authentication
        strengths Multifactor authentication, Passwordless MFA or Phishing-resistant MFA. Any other grant control must
        be combined with 'Require all the selected controls'. A policy that only uses 'Require multifactor
        authentication', or a custom authentication strength, does not meet CIS v8.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.1, L1)

    .EXAMPLE
        Test-MtCisMfaStrengthForEveryUser

        Returns true if an enabled policy requires a built-in MFA authentication strength for all users.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.1
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.1',
        Title = 'Ensure ''MFA Strength'' is required for all users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1110'),
        Control = ('cis-m365:5.2.2.1', 'nist-800-53-r5:IA-2(1)', 'nist-800-53-r5:IA-2(2)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    # The built-in authentication strengths: Multifactor authentication, Passwordless MFA and Phishing-resistant MFA.
    $builtInStrengths = @{
        '00000000-0000-0000-0000-000000000002' = 'Multifactor authentication'
        '00000000-0000-0000-0000-000000000003' = 'Passwordless MFA'
        '00000000-0000-0000-0000-000000000004' = 'Phishing-resistant MFA'
    }

    # Policies that ask for MFA in any form, so that a policy with only 'Require multifactor authentication' is listed.
    $candidates = @($policies | Where-Object { $_.grantControls.authenticationStrength.id -or @($_.grantControls.builtInControls) -contains 'mfa' })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers -ApplicationExclusion Fail)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $strengthId = [string]$policy.grantControls.authenticationStrength.id
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Built-in MFA authentication strength' = $builtInStrengths.ContainsKey($strengthId)
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        $strength = if ($builtInStrengths.ContainsKey($strengthId)) { $builtInStrengths[$strengthId] } elseif ($policy.grantControls.authenticationStrength.displayName) { "$(Get-MtSafeMarkdown -Text ([string]$policy.grantControls.authenticationStrength.displayName)) (custom)" } elseif ($strengthId) { "Custom ($strengthId)" } else { 'None (Require multifactor authentication)' }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; Strength = $strength; UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $passText = 'An enabled Conditional Access policy requires a built-in MFA authentication strength for all users and all resources.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that requires multifactor authentication was found.' } else { 'No enabled Conditional Access policy requires a built-in MFA authentication strength for all users and all resources.' }

    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0

    $resultMd = "| Policy | State | Authentication strength | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $($row.Strength) | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $(if ($row.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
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
