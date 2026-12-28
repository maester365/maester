function Test-MtCisManagedDeviceForAuthentication {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires a compliant device for all users and apps.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy requires a compliant device for all users in all cloud apps. A hybrid joined device may optionally be allowed as an alternative with the OR operator.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.9, L1)

    .EXAMPLE
        Test-MtCisManagedDeviceForAuthentication

        Returns true if an enabled policy requires a compliant device for all users and all cloud apps, optionally allowing a hybrid joined device.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.9
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.9',
        Title = 'Ensure a managed device is required for authentication',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'High',
        ImplementationCost = 'High',
        Mitre = 'T1078.004',
        Control = ('cis-m365:5.2.2.9', 'nist-800-53-r5:IA-3'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy

    $candidates = @($policies | Where-Object { @($_.grantControls.builtInControls) -contains 'compliantDevice' -or @($_.grantControls.builtInControls) -contains 'domainJoinedDevice' })

    $report = foreach ($policy in $candidates) {
        $grants = @($policy.grantControls.builtInControls)
        $otherGrants = @($grants | Where-Object { $_ -ne 'compliantDevice' -and $_ -ne 'domainJoinedDevice' })
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Compliant device required' = $grants -contains 'compliantDevice' -and $otherGrants.Count -eq 0 -and
                -not (Test-MtCaAdditionalOrGrant -GrantControls $policy.grantControls)
            'Operator is OR' = $policy.grantControls.operator -eq 'OR'
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $failedText = $failed -join ', '
        if ($problems.Count -gt 0) { $failedText += " ($($problems -join '; '))" }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; ExcludedApplications = @(Get-MtCisConditionalAccessExcludedApplication -Policy $policy); UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # CIS v8 allows documented resource exclusions here. Maester cannot see whether they are documented, so a pass
    # that relies on a policy with excluded applications needs review.
    $investigate = $testResult -and @($passing | Where-Object { $_.ExcludedApplications.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy requires a compliant device for all users and all cloud apps, optionally allowing a hybrid joined device.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that requires a compliant or hybrid joined device was found.' } else { 'No enabled Conditional Access policy requires a compliant device for all users and all cloud apps.' }

    $resultMd = "| Policy | State | Excluded applications | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $excludedApplications = if ($row.ExcludedApplications.Count -gt 0) { $row.ExcludedApplications -join ', ' } else { 'None' }
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.ExcludedApplications.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $excludedApplications | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }

    if ($investigate) {
        $testResultMarkdown = "$passText However, it excludes applications. CIS allows documented resource exclusions. Confirm each exclusion is documented and reviewed.`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
