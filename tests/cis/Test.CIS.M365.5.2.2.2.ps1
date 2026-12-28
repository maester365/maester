function Test-MtCisPhishingResistantMfaForEveryUser {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires a phishing-resistant authentication strength for all users.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy applies to all users and all resources, with no
        application excluded and no condition that narrows it, and requires an authentication strength that allows
        only Windows Hello for Business (or platform credential), passkeys (FIDO2) and multifactor certificate-based
        authentication. Any other grant control must be combined with 'Require all the selected controls'.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.2, L2)

    .EXAMPLE
        Test-MtCisPhishingResistantMfaForEveryUser

        Returns true if an enabled policy requires phishing-resistant MFA for all users.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.2
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.2',
        Title = 'Ensure ''Phishing-resistant MFA strength'' is required for all users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'High',
        ImplementationCost = 'High',
        Mitre = ('T1078.004', 'T1111'),
        Control = ('cis-m365:5.2.2.2', 'nist-800-53-r5:IA-2(1)', 'nist-800-53-r5:IA-2(8)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    $phishingResistantMethods = @('windowsHelloForBusiness', 'fido2', 'x509CertificateMultiFactor')

    $candidates = @($policies | Where-Object { $_.grantControls.authenticationStrength.id })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers -ApplicationExclusion Fail)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $strength = $policy.grantControls.authenticationStrength
        $allowed = @($strength.allowedCombinations | Where-Object { $_ })
        $otherMethods = @($allowed | Where-Object { $phishingResistantMethods -notcontains $_ })
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Phishing-resistant methods only' = $allowed.Count -gt 0 -and $otherMethods.Count -eq 0
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        if ($otherMethods.Count -gt 0) { $details += "also allows: $($otherMethods -join ', ')" }
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        $strengthName = if ($strength.displayName) { Get-MtSafeMarkdown -Text ([string]$strength.displayName) } else { $strength.id }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; Strength = $strengthName; UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $passText = 'An enabled Conditional Access policy requires phishing-resistant MFA for all users and all resources.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that uses an authentication strength was found.' } else { 'No enabled Conditional Access policy requires phishing-resistant MFA for all users and all resources.' }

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
