function Test-MtAndroidAppProtectionDeviceThreatLevel {
    <#
    .SYNOPSIS
    Ensure every assigned Android app protection policy acts on the device threat level.

    .DESCRIPTION
    Device compliance policies can refuse a rooted Android phone, but they only evaluate a device the
    organization enrolled. On an unenrolled phone the equivalent signal reaches the organization
    through the app protection policy: a mobile threat defense partner such as Microsoft Defender
    reports a threat level for the device, and the policy decides what the managed app does about it.

    Two values decide that together. The maximum allowed device threat level is the gate, and the
    remediation action is what happens when the gate is crossed. A policy can name a strict level and
    still only warn the user, which leaves the data available on a device the organization has been
    told is compromised.

    A level of high accepts every threat the partner reports, so it is treated here as configured but
    not protective.

    This test passes if every Android app protection policy that is assigned to a group sets
    the maximum allowed device threat level to secured, low or medium and blocks or wipes when it is
    exceeded.

    The result is Investigate when some assigned policies meet the requirement and others do not.

    .EXAMPLE
    Test-MtAndroidAppProtectionDeviceThreatLevel

    Returns true if every assigned Android app protection policy blocks or wipes on a device threat signal.

    .LINK
    https://maester.dev/docs/commands/Test-MtAndroidAppProtectionDeviceThreatLevel
    #>
    [MaesterTest(
        Id = 'MT.1249',
        Title = 'Ensure Android app protection policy acts on the device threat level.',
        Product = 'intune',
        Feature = 'app-protection',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1068', 'T1078.004'),
        Control = ('nist-800-53-r5:SI-4', 'nist-800-53-r5:AC-19'),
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
        $testResultMarkdown += "Without an Android app protection policy, no mobile threat defense signal can reach a decision about organization data on an unenrolled Android phone. Create an Android app protection policy, set **Max allowed device threat level** under **Conditional launch** and assign it."
        Add-MtTestResultDetail -Result $testResultMarkdown
        return $false
    }

    # The setting and the assignment are one condition on one policy, so they are evaluated
    # together. Two separate tests cannot express the conjunction: a policy that configures the
    # setting but is not assigned, and a policy that is assigned but does not configure it, would
    # both pass while no user is covered.
    # Read the flag, not only the level: Intune keeps and returns the level whether or not the
    # flag that activates it is on, so a policy can advertise a strong value that is never applied.
    $compliant = @($policies | Where-Object {
            $_.MaximumDeviceThreatLevel -in @('secured', 'low', 'medium') -and
            $_.ThreatRemediationAction -in @('block', 'wipe') -and
            $_.IsAssigned
        })
    $gaps = @($policies | Where-Object { $_.IsAssigned -and -not ($_.MaximumDeviceThreatLevel -in @('secured', 'low', 'medium') -and $_.ThreatRemediationAction -in @('block', 'wipe')) })
    # Pass only when every assigned policy meets the requirement. One strict policy on a pilot group
    # must not pass a tenant whose other assigned policies leave users unprotected, and where both reach
    # a user the policy deployed first takes precedence, so the weaker one can be the one that applies.
    # Some assigned but not all is Investigate.
    $testResult = $compliant.Count -gt 0 -and $gaps.Count -eq 0
    $needsInvestigation = $compliant.Count -gt 0 -and $gaps.Count -gt 0

    $testResultMarkdown = "Found $($policies.Count) Android app protection policy/policies in Intune.`n`n"
    $testResultMarkdown += "| Policy | Maximum device threat level | Action | Assignments |`n"
    $testResultMarkdown += "| --- | --- | --- | --- |`n"
    foreach ($policy in $policies) {
        $threatState = if ($policy.MaximumDeviceThreatLevel) { $policy.MaximumDeviceThreatLevel } else { 'Not configured' }
        $actionState = if ($policy.ThreatRemediationAction) { $policy.ThreatRemediationAction } else { 'Not configured' }
        $assignmentState = if ($policy.IsAssigned) { $policy.AssignmentCount } else { 'None' }
        $testResultMarkdown += "| $($policy.Name) | $threatState | $actionState | $assignmentState |`n"
    }

    if ($testResult) {
        $testResultMarkdown += "`nWell done. Every assigned Android app protection policy blocks or wipes organization data on a device threat signal."
    } elseif ($needsInvestigation) {
        $testResultMarkdown += "`n`n> **Note:** $($gaps.Count) of the assigned policy/policies do not meet this requirement. "
        $testResultMarkdown += "Users whose apps are covered only by those policies are not protected by it, and where a user receives both an assigned policy that meets it and one that does not, the policy deployed first takes precedence, so the weaker one can be the one that applies. "
        $testResultMarkdown += "Which users are protected depends on which policy reaches them, so this needs review."
    } else {
        $unassigned = @($policies | Where-Object { ($_.MaximumDeviceThreatLevel -in @('secured', 'low', 'medium') -and $_.ThreatRemediationAction -in @('block', 'wipe')) -and -not $_.IsAssigned })
        if ($unassigned.Count -gt 0) {
            $testResultMarkdown += "`n$($unassigned.Count) policy/policies meet this requirement but are **not assigned** to any group, "
            $testResultMarkdown += "so they are never applied to a user. Assign the policy to your user groups."
        } else {
            $testResultMarkdown += "`nNo Android app protection policy acts on the device threat level. On an unenrolled Android phone this is one of only two paths by which a compromise can reach a decision about the organization data, and nothing is listening."
        }
    }

    $disagreeing = @($policies | Where-Object { $_.AssignmentSignalsDisagree })
    if ($disagreeing.Count -gt 0) {
        $testResultMarkdown += "`n`n> **Note:** on $($disagreeing.Count) policy/policies the expanded assignments and the "
        $testResultMarkdown += "isAssigned property disagree. They are counted as assigned; review their assignments in Intune."
    }

    $permissive = @($policies | Where-Object { $_.IsAssigned -and $_.MaximumDeviceThreatLevel -eq 'high' })
    if ($permissive.Count -gt 0) {
        $testResultMarkdown += "`n`n> **Note:** $($permissive.Count) assigned policy/policies set the maximum allowed device "
        $testResultMarkdown += "threat level to **high**, which accepts every threat level the partner reports. The condition is "
        $testResultMarkdown += "configured but admits a device reported as high risk."
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$needsInvestigation
    if ($needsInvestigation) {
        return $null
    }
    return $testResult
}
