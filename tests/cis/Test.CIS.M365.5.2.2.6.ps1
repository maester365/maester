function Test-MtCisUserRiskPolicy {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires risk remediation for high user risk.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy applies to all users and all resources, with no
        application excluded, at the high user risk level, requires risk remediation together with a built-in
        authentication strength (Multifactor authentication, Passwordless MFA or Phishing-resistant MFA) under
        'Require all the selected controls', and sets the sign-in frequency to every time. A policy that uses
        'Require password change' or 'Require multifactor authentication' does not meet CIS v8.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.6, L1)

    .EXAMPLE
        Test-MtCisUserRiskPolicy

        Returns true if an enabled user risk policy requires risk remediation with a built-in authentication strength for high risk.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.6
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.6',
        Title = 'Ensure ''Require risk remediation'' is enforced for high risk users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.004',
        Control = ('cis-m365:5.2.2.6', 'nist-800-53-r5:AC-2(12)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM_P2',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy

    # The built-in authentication strengths CIS v8 accepts: Multifactor authentication, Passwordless MFA and
    # Phishing-resistant MFA.
    $builtInStrengthIds = @('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000004')

    $candidates = @($policies | Where-Object { @($_.conditions.userRiskLevels).Count -gt 0 })

    $report = foreach ($policy in $candidates) {
        $frequency = $policy.sessionControls.signInFrequency
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers -TargetedCondition UserRiskLevels -ApplicationExclusion Fail)
        $builtIn = @($policy.grantControls.builtInControls)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'High user risk' = @($policy.conditions.userRiskLevels) -contains 'high'
            'Risk remediation required' = $builtIn -contains 'riskRemediation'
            'Built-in authentication strength' = $builtInStrengthIds -contains [string]$policy.grantControls.authenticationStrength.id
            'Require all the selected controls' = $policy.grantControls.operator -eq 'AND'
            'No password change or MFA control (CIS v8 no longer accepts them)' = $builtIn -notcontains 'passwordChange' -and $builtIn -notcontains 'mfa'
            'Sign-in frequency enabled' = [bool]$frequency.isEnabled
            'Sign-in frequency every time' = $frequency.frequencyInterval -eq 'everyTime'
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $testResult = @($report | Where-Object { $_.Pass }).Count -gt 0
    $passText = 'An enabled Conditional Access policy requires risk remediation with a built-in authentication strength for high user risk.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that uses the user risk condition was found.' } else { 'No enabled Conditional Access policy requires risk remediation with a built-in authentication strength for high user risk.' }

    $resultMd = "| Policy | State | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $(if ($row.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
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
