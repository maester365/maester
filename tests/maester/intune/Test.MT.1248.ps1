function Test-MtAndroidAppProtectionOfflineGracePeriod {
    <#
    .SYNOPSIS
    Ensure every assigned Android app protection policy limits offline access to organization data.

    .DESCRIPTION
    Every revocation an administrator can perform on an unenrolled phone travels through the app
    protection check: disabling the account, removing the user from the assigned group, or issuing a
    selective wipe. The offline grace period is how long the managed app keeps opening organization
    data without that check. A device kept in airplane mode is a device that has not received any of
    those decisions.

    Two settings bound it. The offline grace period blocks access until the app can check in again,
    and the offline interval before wipe removes the organization's data from a device that never
    comes back.

    This test passes if every Android app protection policy that is assigned to a group sets an
    offline grace period of at most 12 hours and wipes organization data after at most 90 days
    offline.

    The result is Investigate when some assigned policies meet the requirement and others do not.

    .EXAMPLE
    Test-MtAndroidAppProtectionOfflineGracePeriod

    Returns true if every assigned Android app protection policy limits offline access to organization data.

    .LINK
    https://maester.dev/docs/commands/Test-MtAndroidAppProtectionOfflineGracePeriod
    #>
    [MaesterTest(
        Id = 'MT.1248',
        Title = 'Ensure Android app protection policy limits offline access to organization data.',
        Product = 'intune',
        Feature = 'app-protection',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Low',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = 'T1078.004',
        Control = ('nist-800-53-r5:AC-12', 'nist-800-53-r5:AC-19'),
        Service = 'Graph',
        License = 'INTUNE_A',
        Author = 'earbona23'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Querying Android app protection policies..."
    try {
        $policies = Get-MtAppProtectionPolicy -Platform Android
    } catch {
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode -in @(401, 403)) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }

        throw
    }

    if ($null -eq $policies) {
        # The helper could not read the data at all: most commonly the DeviceManagementApps.Read.All
        # scope is missing from the connection, or Intune RBAC returned a 403.
        # Report a skip rather than a false security finding.
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    if ($policies.Count -eq 0) {
        $testResultMarkdown = "No Android app protection policies were found in Intune.`n`n"
        $testResultMarkdown += "Without an Android app protection policy, a managed app on an offline phone never re-checks whether the user still has access. Create an Android app protection policy, set the offline grace period under **Conditional launch** and assign it."
        Add-MtTestResultDetail -Result $testResultMarkdown
        return $false
    }

    # The setting and the assignment are one condition on one policy, so they are evaluated
    # together. Two separate tests cannot express the conjunction: a policy that configures the
    # setting but is not assigned, and a policy that is assigned but does not configure it, would
    # both pass while no user is covered.
    # A threshold that was never configured comes back as $null, not 0, and in PowerShell
    # $null -le <n> is $true. Each threshold is therefore checked for $null before it is compared,
    # or an unconfigured policy would pass as if it were under the limit.
    # Both values arrive as ISO 8601 durations ("PT12H", "P90D"), which the helper also returns
    # parsed. Compare the parsed numbers: as strings, 'PT12H' -le 'PT2H' is $true, which would
    # read twelve hours as inside a two-hour limit.
    $compliant = @($policies | Where-Object {
            $null -ne $_.OfflineBeforeAccessCheckHours -and
            $_.OfflineBeforeAccessCheckHours -gt 0 -and $_.OfflineBeforeAccessCheckHours -le 12 -and
            $null -ne $_.OfflineBeforeWipeDays -and
            $_.OfflineBeforeWipeDays -gt 0 -and $_.OfflineBeforeWipeDays -le 90 -and
            $_.IsAssigned
        })
    $gaps = @($policies | Where-Object { $_.IsAssigned -and -not ($null -ne $_.OfflineBeforeAccessCheckHours -and $_.OfflineBeforeAccessCheckHours -gt 0 -and $_.OfflineBeforeAccessCheckHours -le 12 -and $null -ne $_.OfflineBeforeWipeDays -and $_.OfflineBeforeWipeDays -gt 0 -and $_.OfflineBeforeWipeDays -le 90) })
    # Pass only when every assigned policy meets the requirement. One strict policy on a pilot group
    # must not pass a tenant whose other assigned policies leave users unprotected, and where both reach
    # a user the policy deployed first takes precedence, so the weaker one can be the one that applies.
    # Some assigned but not all is Investigate.
    $testResult = $compliant.Count -gt 0 -and $gaps.Count -eq 0
    $needsInvestigation = $compliant.Count -gt 0 -and $gaps.Count -gt 0

    $testResultMarkdown = "Found $($policies.Count) Android app protection policy/policies in Intune.`n`n"
    $testResultMarkdown += "| Policy | Offline grace period | Offline interval before wipe | Assignments |`n"
    $testResultMarkdown += "| --- | --- | --- | --- |`n"
    foreach ($policy in $policies) {
        $graceState = if ($null -eq $policy.OfflineBeforeAccessCheckHours) { 'Not configured' } else { "$($policy.OfflineBeforeAccessCheckHours) h" }
        $wipeState = if ($null -eq $policy.OfflineBeforeWipeDays) { 'Not configured' } else { "$($policy.OfflineBeforeWipeDays) d" }
        $assignmentState = if ($policy.IsAssigned) { $policy.AssignmentCount } else { 'None' }
        $testResultMarkdown += "| $($policy.Name) | $graceState | $wipeState | $assignmentState |`n"
    }

    if ($testResult) {
        $testResultMarkdown += "`nWell done. Every assigned Android app protection policy limits offline access to organization data."
    } elseif ($needsInvestigation) {
        $testResultMarkdown += "`n`n> **Note:** $($gaps.Count) of the assigned policy/policies do not meet this requirement. "
        $testResultMarkdown += "Users whose apps are covered only by those policies are not protected by it, and where a user receives both an assigned policy that meets it and one that does not, the policy deployed first takes precedence, so the weaker one can be the one that applies. "
        $testResultMarkdown += "Which users are protected depends on which policy reaches them, so this needs review."
    } else {
        $unassigned = @($policies | Where-Object { ($null -ne $_.OfflineBeforeAccessCheckHours -and $_.OfflineBeforeAccessCheckHours -gt 0 -and $_.OfflineBeforeAccessCheckHours -le 12 -and $null -ne $_.OfflineBeforeWipeDays -and $_.OfflineBeforeWipeDays -gt 0 -and $_.OfflineBeforeWipeDays -le 90) -and -not $_.IsAssigned })
        if ($unassigned.Count -gt 0) {
            $testResultMarkdown += "`n$($unassigned.Count) policy/policies meet this requirement but are **not assigned** to any group, "
            $testResultMarkdown += "so they are never applied to a user. Assign the policy to your user groups."
        } else {
            $testResultMarkdown += "`nNo Android app protection policy bounds offline access. A phone that stays offline keeps opening organization data without ever receiving a revocation, an account disable or a selective wipe."
        }
    }

    $disagreeing = @($policies | Where-Object { $_.AssignmentSignalsDisagree })
    if ($disagreeing.Count -gt 0) {
        $testResultMarkdown += "`n`n> **Note:** on $($disagreeing.Count) policy/policies the expanded assignments and the "
        $testResultMarkdown += "isAssigned property disagree. They are counted as assigned; review their assignments in Intune."
    }


    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$needsInvestigation
    if ($needsInvestigation) {
        return $null
    }
    return $testResult
}
