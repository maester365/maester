function Test-MtCisGuestPeriodicReauthentication {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires guest users to sign in again at least every 24 hours.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy that applies to guest users (All users, or the guest
        and external user types B2B collaboration guest, local guest and other external user, from all external
        tenants, with none of those types excluded) in all resources sets a sign-in frequency of 24 hours or less, and
        is not narrowed by locations, platforms, devices, authentication flows, client apps or risk. Policies that apply
        only at a user or sign-in risk level are not counted. Every time is accepted as stricter than CIS v8. Excluded
        applications are listed, and the result asks for investigation, because CIS allows documented exclusions.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.18, L1)

    .EXAMPLE
        Test-MtCisGuestPeriodicReauthentication

        Returns true if an enabled policy makes guest users sign in again at least every 24 hours.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.18
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.18',
        Title = 'Ensure that periodic reauthentication is required for guest users',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1550.004',
        Control = ('cis-m365:5.2.2.18', 'nist-800-53-r5:AC-12'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Maximum sign-in frequency in hours for guest users.
        [ValidateRange(1, 720)]
        [int] $MaximumSignInFrequencyHours = 24
    )

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    $guestTypes = @('b2bCollaborationGuest', 'internalGuest', 'otherExternalUser')

    $candidates = @($policies | Where-Object { $_.sessionControls.signInFrequency.isEnabled -eq $true -and (@($_.conditions.signInRiskLevels | Where-Object { $_ }).Count -eq 0 -and @($_.conditions.userRiskLevels | Where-Object { $_ }).Count -eq 0) })

    $report = foreach ($policy in $candidates) {
        $users = $policy.conditions.users
        $includedUsers = @($users.includeUsers | Where-Object { $_ })
        # Graph returns guestOrExternalUserTypes as one comma-separated string.
        $includedTypes = @(([string]$users.includeGuestsOrExternalUsers.guestOrExternalUserTypes) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $excludedTypes = @(([string]$users.excludeGuestsOrExternalUsers.guestOrExternalUserTypes) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $allGuestTypes = @($guestTypes | Where-Object { $includedTypes -notcontains $_ }).Count -eq 0 -and $users.includeGuestsOrExternalUsers.externalTenants.membershipKind -eq 'all'
        $includesGuests = $includedUsers -contains 'All' -or $includedUsers -contains 'GuestsOrExternalUsers' -or $allGuestTypes
        $excludesGuests = @($users.excludeUsers) -contains 'GuestsOrExternalUsers' -or @($excludedTypes | Where-Object { $guestTypes -contains $_ }).Count -gt 0

        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users Guests)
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
            'Includes all guest and external user types' = [bool]$includesGuests
            'Excludes no guest or external user type' = -not $excludesGuests
            'Scope covers the required apps and conditions' = $problems.Count -eq 0
            'Sign-in frequency within limit' = [bool]$frequencyOk
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $failedText = $failed -join ', '
        if ($problems.Count -gt 0) { $failedText += " ($($problems -join '; '))" }
        [pscustomobject]@{
            Name                 = $policy.displayName
            State                = $policy.state
            ExcludedApplications = @(Get-MtCisConditionalAccessExcludedApplication -Policy $policy)
            UserExclusions       = Get-MtCisConditionalAccessUserExclusion -Policy $policy
            Failed               = $failedText
            Pass                 = $failed.Count -eq 0
        }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # CIS asks that any exclusion is documented; Maester cannot see that, so a pass that relies on excluded
    # applications needs review.
    $investigate = $testResult -and @($passing | Where-Object { $_.ExcludedApplications.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy makes guest users sign in again at least every 24 hours.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that sets a sign-in frequency was found.' } else { 'No enabled Conditional Access policy makes all guest users sign in again at least every 24 hours.' }

    $resultMd = "| Policy | State | Excluded applications | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $excludedApplications = if ($row.ExcludedApplications.Count -gt 0) { $row.ExcludedApplications -join ', ' } else { 'None' }
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.ExcludedApplications.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $excludedApplications | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }

    if ($investigate) {
        $testResultMarkdown = "$passText However, it excludes applications. Confirm each exclusion is documented and reviewed.`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
