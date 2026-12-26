function Test-MtCisAdminSignInFrequency {
    <#
    .SYNOPSIS
        Checks that administrative roles have a short sign-in frequency and non-persistent browser sessions.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy sets a sign-in frequency of no more than the allowed
        number of hours, or every time (stricter than CIS v8), and disables persistent browser sessions for every assigned
        administrator in all resources, with no application excluded. CIS v8 covers every built-in role with a
        tenant-wide active or eligible assignment (under Directory roles) and every holder of a custom or scoped role
        (as a user or through an included group), instead of a fixed list of roles.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.4, L1)

    .EXAMPLE
        Test-MtCisAdminSignInFrequency

        Returns true if an enabled policy limits sign-in frequency and browser persistence for administrators.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.4
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.4',
        Title = 'Ensure Sign-in frequency is enabled and browser sessions are not persistent for Administrative users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'privileged-access',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1550.004',
        Control = ('cis-m365:5.2.2.4', 'nist-800-53-r5:AC-12'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Maximum sign-in frequency in hours for administrative roles.
        [ValidateRange(1, 720)]
        [int] $MaximumSignInFrequencyHours = 4
    )

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    Write-Verbose 'Getting the assigned administrative roles...'
    $scope = Get-MtCisAssignedAdministratorScope
    if (@($scope.RoleIds).Count -eq 0 -and @($scope.Principals).Count -eq 0) {
        # Every tenant has at least one administrator, so an empty list means the assignments were not read; checking
        # policies against it would pass any policy.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No directory role assignment was read, so the administrators to cover are unknown. Check that the connection can read role management data (RoleManagement.Read.Directory).'
        return $null
    }

    $candidates = @($policies | Where-Object { $_.sessionControls.persistentBrowser.isEnabled })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AssignedAdministratorRoles -ApplicationExclusion Fail)
        $coverage = Get-MtCisAdministratorRoleCoverage -Policy $policy -Scope $scope
        $frequency = $policy.sessionControls.signInFrequency
        $frequencyHours = $null
        if ($frequency.frequencyInterval -eq 'timeBased') {
            if ($frequency.type -eq 'hours') {
                $frequencyHours = [int]$frequency.value
            } elseif ($frequency.type -eq 'days') {
                $frequencyHours = [int]$frequency.value * 24
            }
        }
        $frequencyOk = $frequency.frequencyInterval -eq 'everyTime' -or ($null -ne $frequencyHours -and $frequencyHours -le $MaximumSignInFrequencyHours)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Covers every assigned administrator' = $coverage.Problems.Count -eq 0
            'Sign-in frequency enabled' = [bool]$frequency.isEnabled
            'Sign-in frequency within limit' = [bool]$frequencyOk
            'Persistent browser disabled' = $policy.sessionControls.persistentBrowser.isEnabled -eq $true -and $policy.sessionControls.persistentBrowser.mode -eq 'never'
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($coverage.Problems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        [pscustomobject]@{ Name = $policy.displayName; State = $policy.state; Unverified = @($coverage.Unverified); UserExclusions = (Get-MtCisConditionalAccessUserExclusion -Policy $policy); Failed = $failedText; Pass = $failed.Count -eq 0 }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # A role holder that is not listed by ID may be a member of an included group whose members could not be read.
    $investigate = $testResult -and @($passing | Where-Object { $_.Unverified.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy limits the sign-in frequency and disables persistent browser sessions for every assigned administrator.'
    $investigateText = 'An enabled Conditional Access policy limits the sign-in frequency and disables persistent browser sessions for the assigned administrative roles, but the members of an included group could not be read, so some role holders could not be confirmed.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that configures persistent browser sessions was found.' } else { 'No enabled Conditional Access policy limits the sign-in frequency and disables persistent browser sessions for every assigned administrator.' }

    $resultMd = "| Policy | State | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.Unverified.Count -gt 0) { "🔍 Investigate (not confirmed: $($row.Unverified -join ', '))" } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }
    if (-not $scope.EligibleChecked) {
        $resultMd += "`nEligible (PIM) role assignments were not read, because the tenant has no Microsoft Entra ID P2 or Governance licence. Only active assignments are checked.`n"
    }

    if ($investigate) {
        $testResultMarkdown = "$investigateText`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
