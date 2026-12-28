function Test-MtAndroidAppProtectionDataTransfer {
    <#
    .SYNOPSIS
    Ensure every assigned Android app protection policy keeps organization data inside managed apps.

    .DESCRIPTION
    This is the control a device compliance policy cannot provide. A tenant can require a compliant,
    locked, up-to-date Android phone and still let a user share an attachment from Outlook into a
    personal cloud drive, paste a customer list into a note-taking app, or let the Google backup copy
    the app's data to a personal account.

    Four settings decide whether organization data can leave the managed boundary: where the app may
    send data, what the clipboard may carry out, whether "Save as" to a personal location is allowed,
    and whether the app's data is included in the device backup. Any one of them left open is a route
    out, so all four are read from the same policy.

    This test passes if every Android app protection policy that is assigned to a group
    restricts data transfer and clipboard sharing to managed apps, blocks save-as to personal
    locations and blocks the app data backup.

    The result is Investigate when some assigned policies meet the requirement and others do not.

    .EXAMPLE
    Test-MtAndroidAppProtectionDataTransfer

    Returns true if every assigned Android app protection policy blocks organization data from leaving managed apps.

    .LINK
    https://maester.dev/docs/commands/Test-MtAndroidAppProtectionDataTransfer
    #>
    [MaesterTest(
        Id = 'MT.1245',
        Title = 'Ensure Android app protection policy keeps organization data inside managed apps.',
        Product = 'intune',
        Feature = 'app-protection',
        Area = 'data-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1115', 'T1567.002'),
        Control = ('nist-800-53-r5:AC-4', 'nist-800-53-r5:AC-19'),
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
        $testResultMarkdown += "Without an Android app protection policy, organization data in Outlook, Teams and the Office apps can be shared or saved into any personal app on the device. Create an Android app protection policy, restrict data transfer to managed apps and assign it."
        Add-MtTestResultDetail -Result $testResultMarkdown
        return $false
    }

    # The setting and the assignment are one condition on one policy, so they are evaluated
    # together. Two separate tests cannot express the conjunction: a policy that configures the
    # setting but is not assigned, and a policy that is assigned but does not configure it, would
    # both pass while no user is covered.
    $compliant = @($policies | Where-Object {
            $_.OutboundDataTransfer -in @('managedApps', 'none') -and
            $_.ClipboardSharingLevel -in @('managedApps', 'managedAppsWithPasteIn', 'blocked') -and
            $_.SaveAsBlocked -and $_.DataBackupBlocked -and
            $_.IsAssigned
        })
    $gaps = @($policies | Where-Object { $_.IsAssigned -and -not ($_.OutboundDataTransfer -in @('managedApps', 'none') -and $_.ClipboardSharingLevel -in @('managedApps', 'managedAppsWithPasteIn', 'blocked') -and $_.SaveAsBlocked -and $_.DataBackupBlocked) })
    # Pass only when every assigned policy meets the requirement. One strict policy on a pilot group
    # must not pass a tenant whose other assigned policies leave users unprotected, and where both reach
    # a user the policy deployed first takes precedence, so the weaker one can be the one that applies.
    # Some assigned but not all is Investigate.
    $testResult = $compliant.Count -gt 0 -and $gaps.Count -eq 0
    $needsInvestigation = $compliant.Count -gt 0 -and $gaps.Count -gt 0

    $testResultMarkdown = "Found $($policies.Count) Android app protection policy/policies in Intune.`n`n"
    $testResultMarkdown += "| Policy | Send data to | Clipboard | Save as | App data backup | Assignments |`n"
    $testResultMarkdown += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($policy in $policies) {
        $outboundState = if ($policy.OutboundDataTransfer) { $policy.OutboundDataTransfer } else { 'Not configured' }
        $clipboardState = if ($policy.ClipboardSharingLevel) { $policy.ClipboardSharingLevel } else { 'Not configured' }
        $saveAsState = if ($policy.SaveAsBlocked) { 'Blocked' } else { 'Allowed' }
        $backupState = if ($policy.DataBackupBlocked) { 'Blocked' } else { 'Allowed' }
        $assignmentState = if ($policy.IsAssigned) { $policy.AssignmentCount } else { 'None' }
        $testResultMarkdown += "| $($policy.Name) | $outboundState | $clipboardState | $saveAsState | $backupState | $assignmentState |`n"
    }

    if ($testResult) {
        $testResultMarkdown += "`nWell done. Every assigned Android app protection policy keeps organization data inside managed apps."
    } elseif ($needsInvestigation) {
        $testResultMarkdown += "`n`n> **Note:** $($gaps.Count) of the assigned policy/policies do not meet this requirement. "
        $testResultMarkdown += "Users whose apps are covered only by those policies are not protected by it, and where a user receives both an assigned policy that meets it and one that does not, the policy deployed first takes precedence, so the weaker one can be the one that applies. "
        $testResultMarkdown += "Which users are protected depends on which policy reaches them, so this needs review."
    } else {
        $unassigned = @($policies | Where-Object { ($_.OutboundDataTransfer -in @('managedApps', 'none') -and $_.ClipboardSharingLevel -in @('managedApps', 'managedAppsWithPasteIn', 'blocked') -and $_.SaveAsBlocked -and $_.DataBackupBlocked) -and -not $_.IsAssigned })
        if ($unassigned.Count -gt 0) {
            $testResultMarkdown += "`n$($unassigned.Count) policy/policies meet this requirement but are **not assigned** to any group, "
            $testResultMarkdown += "so they are never applied to a user. Assign the policy to your user groups."
        } else {
            $testResultMarkdown += "`nNo Android app protection policy keeps organization data inside managed apps. Mail, files and chat content can be shared, saved or backed up into personal apps and personal cloud accounts, and the device can be fully compliant while that happens."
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
