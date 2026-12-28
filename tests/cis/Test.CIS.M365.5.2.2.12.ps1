function Test-MtCisBlockDeviceCodeFlow {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy blocks the device code authentication flow for all users.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy blocks the device code flow for all users and all resources. Excluded applications are allowed when documented (CIS v8), so they are listed and the result asks for investigation. Attackers use device code phishing to obtain tokens without ever seeing the password or the MFA prompt.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.12, L1)

    .EXAMPLE
        Test-MtCisBlockDeviceCodeFlow

        Returns true if an enabled policy blocks the device code flow.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.12
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.12',
        Title = 'Ensure the device code sign-in flow is blocked',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1528', 'T1566'),
        Control = ('cis-m365:5.2.2.12', 'nist-800-53-r5:CM-7'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy

    # Graph returns transferMethods as one comma-separated string or as an array.
    $candidates = @($policies | Where-Object { @((@($_.conditions.authenticationFlows.transferMethods) -join ',') -split ',' | ForEach-Object { $_.Trim() }) -contains 'deviceCodeFlow' })

    $report = foreach ($policy in $candidates) {
        $methods = @((@($policy.conditions.authenticationFlows.transferMethods) -join ',') -split ',' | ForEach-Object { $_.Trim() })
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers -TargetedCondition AuthenticationFlows)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Device code flow' = $methods -contains 'deviceCodeFlow'
            'Block access' = @($policy.grantControls.builtInControls) -contains 'block'
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; ExcludedApplications = @(Get-MtCisConditionalAccessExcludedApplication -Policy $policy); UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # CIS v8 allows documented resource exclusions here. Maester cannot see whether they are documented, so a pass
    # that relies on a policy with excluded applications needs review.
    $investigate = $testResult -and @($passing | Where-Object { $_.ExcludedApplications.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy blocks the device code flow for all users.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that targets the device code flow was found.' } else { 'No enabled Conditional Access policy blocks the device code flow for all users.' }

    $resultMd = "| Policy | State | Excluded applications | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $excludedApplications = if ($row.ExcludedApplications.Count -gt 0) { $row.ExcludedApplications -join ', ' } else { 'None' }
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.ExcludedApplications.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $excludedApplications | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }

    if ($investigate) {
        $testResultMarkdown = "$passText However, it excludes applications. CIS allows documented exclusions, and expects Device Registration Service (01cb2876-7ebd-4aa4-9cc9-d28bd4d359a9) to be excluded where devices such as Teams Rooms register through device code flow. Confirm each exclusion is documented and reviewed.`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
