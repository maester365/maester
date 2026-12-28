function Test-MtCisPeriodicReauthentication {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy limits the sign-in frequency for all users.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy sets a sign-in frequency of no more than the allowed number of days, or every time, for all users in all resources. Policies that apply only to risky sign-ins are not counted. Every time is accepted as stricter than CIS v8. Excluded applications are allowed when documented (CIS v8), so they are listed and the result asks for investigation.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.13, L1)

    .EXAMPLE
        Test-MtCisPeriodicReauthentication

        Returns true if an enabled policy requires periodic reauthentication for all users.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.13
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.13',
        Title = 'Ensure that periodic reauthentication is required for all users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1550.004',
        Control = ('cis-m365:5.2.2.13', 'nist-800-53-r5:AC-12'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Maximum sign-in frequency in days for all users.
        [ValidateRange(1, 90)]
        [int] $MaximumSignInFrequencyDays = 7
    )

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy

    $candidates = @($policies | Where-Object { $_.sessionControls.signInFrequency.isEnabled -eq $true -and (@($_.conditions.signInRiskLevels | Where-Object { $_ }).Count -eq 0 -and @($_.conditions.userRiskLevels | Where-Object { $_ }).Count -eq 0) })

    $report = foreach ($policy in $candidates) {
        $frequency = $policy.sessionControls.signInFrequency
        $frequencyHours = $null
        if ($frequency.frequencyInterval -eq 'timeBased') {
            if ($frequency.type -eq 'hours') {
                $frequencyHours = [int]$frequency.value
            } elseif ($frequency.type -eq 'days') {
                $frequencyHours = [int]$frequency.value * 24
            }
        }
        $frequencyOk = $frequency.frequencyInterval -eq 'everyTime' -or ($null -ne $frequencyHours -and $frequencyHours -le ($MaximumSignInFrequencyDays * 24))
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Sign-in frequency enabled' = [bool]$frequency.isEnabled
            'Sign-in frequency within limit' = [bool]$frequencyOk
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
    $passText = 'An enabled Conditional Access policy requires periodic reauthentication for all users.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that configures sign-in frequency was found.' } else { 'No enabled Conditional Access policy requires periodic reauthentication within the allowed limit for all users.' }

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
