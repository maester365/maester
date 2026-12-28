function Test-MtIosAppProtectionMinimumVersion {
    <#
    .SYNOPSIS
    Ensure every assigned iOS app protection policy requires a minimum OS and app version.

    .DESCRIPTION
    On an unenrolled phone, the conditional launch rules of an app protection policy are the only
    lever the organization has over how old the platform underneath its data is allowed to be. There
    is no compliance evaluation, no update ring and no device inventory: either the policy refuses to
    open the app on an outdated iOS or app version, or it does not.

    Two versions matter. The iOS version is the platform whose protections the whole app protection
    model rests on, and the app version is the Intune App SDK that enforces the policy; an old app
    can predate the settings the policy relies on.

    Both are optional free-text settings in Intune and are returned empty when they were never
    configured, so this test treats an empty value as not configured rather than as a version that
    compares favourably.

    This test passes if every iOS app protection policy that is assigned to a group sets both
    a minimum OS version and a minimum app version.

    The result is Investigate when some assigned policies meet the requirement and others do not.

    .EXAMPLE
    Test-MtIosAppProtectionMinimumVersion

    Returns true if every assigned iOS app protection policy requires a minimum OS and app version.

    .LINK
    https://maester.dev/docs/commands/Test-MtIosAppProtectionMinimumVersion
    #>
    [MaesterTest(
        Id = 'MT.1241',
        Title = 'Ensure iOS app protection policy requires a minimum OS and app version.',
        Product = 'intune',
        Feature = 'app-protection',
        Area = 'devices',
        ResourceType = 'Tenant',
        Severity = 'Low',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = ('T1203', 'T1068'),
        Control = ('nist-800-53-r5:SI-2', 'nist-800-53-r5:AC-19'),
        Service = 'Graph',
        License = 'INTUNE_A',
        Author = 'earbona23'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Querying iOS app protection policies..."
    try {
        $policies = Get-MtAppProtectionPolicy -Platform iOS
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
        $testResultMarkdown = "No iOS app protection policies were found in Intune.`n`n"
        $testResultMarkdown += "Without an iOS app protection policy, organization data opens on any iOS version the phone happens to run. Create an iOS app protection policy, set a minimum OS and app version under **Conditional launch** and assign it."
        Add-MtTestResultDetail -Result $testResultMarkdown
        return $false
    }

    # The setting and the assignment are one condition on one policy, so they are evaluated
    # together. Two separate tests cannot express the conjunction: a policy that configures the
    # setting but is not assigned, and a policy that is assigned but does not configure it, would
    # both pass while no user is covered.
    # An unconfigured version is an empty string or $null, never a low version number. Comparing
    # it against a target would be a string comparison against nothing, so presence is what is
    # checked here and the chosen floor is left to the organization.
    $compliant = @($policies | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_.MinimumRequiredOsVersion) -and
            -not [string]::IsNullOrWhiteSpace($_.MinimumRequiredAppVersion) -and
            $_.IsAssigned
        })
    $gaps = @($policies | Where-Object { $_.IsAssigned -and -not (-not [string]::IsNullOrWhiteSpace($_.MinimumRequiredOsVersion) -and -not [string]::IsNullOrWhiteSpace($_.MinimumRequiredAppVersion)) })
    # Pass only when every assigned policy meets the requirement. One strict policy on a pilot group
    # must not pass a tenant whose other assigned policies leave users unprotected, and where both reach
    # a user the policy deployed first takes precedence, so the weaker one can be the one that applies.
    # Some assigned but not all is Investigate.
    $testResult = $compliant.Count -gt 0 -and $gaps.Count -eq 0
    $needsInvestigation = $compliant.Count -gt 0 -and $gaps.Count -gt 0

    $testResultMarkdown = "Found $($policies.Count) iOS app protection policy/policies in Intune.`n`n"
    $testResultMarkdown += "| Policy | Minimum iOS version | Minimum app version | Minimum SDK version | Assignments |`n"
    $testResultMarkdown += "| --- | --- | --- | --- | --- |`n"
    foreach ($policy in $policies) {
        $osState = if ([string]::IsNullOrWhiteSpace($policy.MinimumRequiredOsVersion)) { 'Not configured' } else { $policy.MinimumRequiredOsVersion }
        $appState = if ([string]::IsNullOrWhiteSpace($policy.MinimumRequiredAppVersion)) { 'Not configured' } else { $policy.MinimumRequiredAppVersion }
        $sdkState = if ([string]::IsNullOrWhiteSpace($policy.MinimumRequiredSdkVersion)) { 'Not configured' } else { $policy.MinimumRequiredSdkVersion }
        $assignmentState = if ($policy.IsAssigned) { $policy.AssignmentCount } else { 'None' }
        $testResultMarkdown += "| $($policy.Name) | $osState | $appState | $sdkState | $assignmentState |`n"
    }

    if ($testResult) {
        $testResultMarkdown += "`nWell done. Every assigned iOS app protection policy requires a minimum OS and app version."
    } elseif ($needsInvestigation) {
        $testResultMarkdown += "`n`n> **Note:** $($gaps.Count) of the assigned policy/policies do not meet this requirement. "
        $testResultMarkdown += "Users whose apps are covered only by those policies are not protected by it, and where a user receives both an assigned policy that meets it and one that does not, the policy deployed first takes precedence, so the weaker one can be the one that applies. "
        $testResultMarkdown += "Which users are protected depends on which policy reaches them, so this needs review."
    } else {
        $unassigned = @($policies | Where-Object { (-not [string]::IsNullOrWhiteSpace($_.MinimumRequiredOsVersion) -and -not [string]::IsNullOrWhiteSpace($_.MinimumRequiredAppVersion)) -and -not $_.IsAssigned })
        if ($unassigned.Count -gt 0) {
            $testResultMarkdown += "`n$($unassigned.Count) policy/policies meet this requirement but are **not assigned** to any group, "
            $testResultMarkdown += "so they are never applied to a user. Assign the policy to your user groups."
        } else {
            $testResultMarkdown += "`nNo iOS app protection policy requires a minimum OS and app version. Organization data opens in the managed apps on any iOS version the device happens to run, including versions with publicly known and exploited vulnerabilities."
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
