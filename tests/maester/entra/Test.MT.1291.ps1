function Test-MtEntraEmergencyAccessHardDeletion {
    <#
    .SYNOPSIS
    Checks that the emergency access accounts have Hard Deletion Protection enabled.

    .DESCRIPTION
    Reads the accounts and groups in the EmergencyAccessAccounts setting and checks that each one has
    isHardDeleteProtectionEnabled set to true. For a configured group, the group and every user in it are
    checked.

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
        Area = 'data-protection',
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

    $Accounts = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts)
    if ($Accounts.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No emergency access accounts are configured in the EmergencyAccessAccounts setting. See ' +
            '[Emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts) ' +
            'to add them.'
        )
        return $null
    }

    # A configured group is checked, and so is every user in it: deleting a member removes that
    # account even when the group survives.
    $Entries = [System.Collections.Generic.List[object]]::new()
    foreach ($Account in $Accounts) {
        if ($Account.Type -eq 'group') {
            $Entries.Add([pscustomobject]@{ Type = 'Group'; Id = $Account.ObjectId })
            foreach ($Member in @(Get-MtGroupMember -GroupId $Account.ObjectId)) {
                if ($Member.'@odata.type' -eq '#microsoft.graph.user') {
                    $Entries.Add([pscustomobject]@{ Type = 'User'; Id = $Member.id })
                }
            }
        } else {
            $Entries.Add([pscustomobject]@{ Type = 'User'; Id = $Account.ObjectId })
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
