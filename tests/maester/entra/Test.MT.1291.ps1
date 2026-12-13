function Test-MtEntraEmergencyAccessHardDeletion {
    <#
    .SYNOPSIS
    Checks that the emergency access accounts have Hard Deletion Protection enabled.

    .DESCRIPTION
    Reads the accounts and groups in the EmergencyAccessAccounts setting and checks that each one has
    isHardDeleteProtectionEnabled set to true. For a configured group, the group and every user and nested
    group in it are checked. An entry configured by object ID that is soft deleted or missing is reported
    as such.

    The result is Failed when an emergency access account or group is not protected, is soft deleted or
    cannot be found. The test is skipped when no emergency access accounts are configured.

    Hard Deletion Protection is in preview and the property is only available in Microsoft Graph beta.

    .EXAMPLE
    Invoke-Maester -TestId MT.1291 -IncludePreview

    .LINK
    https://maester.dev/docs/tests/MT.1291
    #>
    [MaesterTest(
        Id = 'MT.1291',
        Title = 'Emergency access accounts should have Hard Deletion Protection enabled (Preview).',
        Product = 'entra',
        Feature = 'backup-and-recovery',
        Area = 'privileged-access',
        ResourceType = 'User',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1485', 'T1531'),
        Service = 'Graph',
        Lifecycle = 'Preview',
        Author = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    # An entry configured by object ID is checked as it is, so an account that is already soft deleted
    # is reported as Soft deleted instead of stopping the test. Entries configured by user principal
    # name or mail are resolved first.
    $Configured = [System.Collections.Generic.List[object]]::new()
    $ToResolve = @()
    foreach ($Account in @($EmergencyAccessAccounts | Where-Object { $_ })) {
        $Type = if ($Account.Type -and ([string]$Account.Type).ToLower() -eq 'group') { 'Group' } else { 'User' }
        $ParsedId = [guid]::Empty
        if ($Account.Id -and [guid]::TryParse([string]$Account.Id, [ref]$ParsedId)) {
            $Configured.Add([pscustomobject]@{ Type = $Type; Id = $ParsedId.ToString() })
        } else {
            $ToResolve += $Account
        }
    }
    if ($ToResolve.Count -gt 0) {
        foreach ($Account in @(Get-MtEmergencyAccessAccount -Account $ToResolve)) {
            $Type = if ($Account.Type -eq 'group') { 'Group' } else { 'User' }
            $Configured.Add([pscustomobject]@{ Type = $Type; Id = ([guid]$Account.ObjectId).ToString() })
        }
    }

    if ($Configured.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No emergency access accounts are configured in the EmergencyAccessAccounts setting. See ' +
            '[Emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts) ' +
            'to add them.'
        )
        return $null
    }

    # A configured group is checked, and so is every user and nested group in it: deleting a member
    # removes that account even when the group survives. Each group is expanded once, so a group that
    # sits in several places (or in a cycle) is not read again.
    $Entries = [System.Collections.Generic.List[object]]::new()
    $Pending = [System.Collections.Generic.Queue[string]]::new()
    $Expanded = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($Entry in $Configured) {
        $Entries.Add($Entry)
        if ($Entry.Type -eq 'Group') { $Pending.Enqueue($Entry.Id) }
    }
    while ($Pending.Count -gt 0) {
        $GroupId = $Pending.Dequeue()
        if (-not $Expanded.Add($GroupId)) { continue }
        foreach ($Member in @(Get-MtGroupMember -GroupId $GroupId)) {
            switch ([string]$Member.'@odata.type') {
                '#microsoft.graph.user' { $Entries.Add([pscustomobject]@{ Type = 'User'; Id = $Member.id }) }
                '#microsoft.graph.group' {
                    $Entries.Add([pscustomobject]@{ Type = 'Group'; Id = $Member.id })
                    $Pending.Enqueue(([guid]$Member.id).ToString())
                }
            }
        }
    }

    $Seen = @{}
    $Rows = [System.Collections.Generic.List[object]]::new()
    foreach ($Entry in $Entries) {
        $Key = "$($Entry.Type)|$(([guid]$Entry.Id).ToString())"
        if ($Seen.ContainsKey($Key)) { continue }
        $Seen[$Key] = $true
        $Rows.Add((Get-MtEntraHardDeletionObjectStatus -Configured $Entry))
    }

    $Failing = @($Rows | Where-Object { $_.Status -ne 'Protected' })
    if ($Failing.Count -gt 0) {
        $Result = "$($Failing.Count) of $($Rows.Count) emergency access object(s) do not have Hard " +
            "Deletion Protection enabled, or are deleted or missing.`n`n" +
            (Format-MtEntraHardDeletionTable -InputObject $Failing -StateProperty Status -StateHeading Status)
        Add-MtTestResultDetail -Result $Result
        return $false
    }

    Add-MtTestResultDetail -Result (
        "Well done. All $($Rows.Count) emergency access object(s) have Hard Deletion Protection enabled.`n`n" +
        (Format-MtEntraHardDeletionTable -InputObject $Rows -StateProperty Status -StateHeading Status)
    )
    return $true
}
