function Test-MtEntraGlobalAdminHardDeletion {
    <#
    .SYNOPSIS
    Checks that the cloud-only Global Administrators have Hard Deletion Protection enabled.

    .DESCRIPTION
    Reads the users and role-assignable groups that hold the Global Administrator role, active or PIM
    eligible, and checks that each cloud-only user and each group has isHardDeleteProtectionEnabled set to
    true. Users synchronized from on-premises Active Directory cannot be protected, so they are listed but do
    not fail the test.

    The result is Failed when a cloud-only Global Administrator or a group that holds the role is not
    protected.

    Hard Deletion Protection is in preview and the property is only available in Microsoft Graph beta.

    .EXAMPLE
    Invoke-Maester -TestId MT.1292 -IncludePreview

    .LINK
    https://maester.dev/docs/tests/MT.1292
    #>
    [MaesterTest(
        Id = 'MT.1292',
        Title = 'Cloud-only Global Administrators should have Hard Deletion Protection enabled (Preview).',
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
    param()

    $GlobalAdministratorRoleId = '62e90394-69f5-4237-9190-012177145e10'

    $RoleAssignments = Get-MtDirectoryRoleAssignment -RoleId $GlobalAdministratorRoleId -ExpandPrincipal
    $GroupIds = @($RoleAssignments.Assignments.principal |
            Where-Object { $_.'@odata.type' -eq '#microsoft.graph.group' } |
            ForEach-Object { ([guid]$_.id).ToString() } | Sort-Object -Unique)
    $Users = @(Get-MtRoleUserSyncStatus -RoleId $GlobalAdministratorRoleId)
    $CloudUsers = @($Users | Where-Object { $_.onPremisesSyncEnabled -ne $true })
    $SyncedUsers = @($Users | Where-Object { $_.onPremisesSyncEnabled -eq $true })

    $Notes = ''
    if (-not $RoleAssignments.EligibleChecked) {
        $Notes += "`n`nPIM eligible assignments were not read, because the tenant has no Microsoft Entra ID P2 " +
            'or Governance licence. Only active Global Administrators were checked.'
    }
    if ($SyncedUsers.Count -gt 0) {
        $SyncedRows = @($SyncedUsers | ForEach-Object {
                [pscustomobject]@{ Type = 'User'; Id = $_.id; DisplayName = $_.displayName; Source = 'Synchronized' }
            })
        $Notes += "`n`n$($SyncedUsers.Count) Global Administrator(s) are synchronized from on-premises Active " +
            'Directory. Hard Deletion Protection does not support them, and Global Administrators should be ' +
            "cloud-only accounts:`n`n" +
            (Format-MtEntraHardDeletionTable -InputObject $SyncedRows -StateProperty Source -StateHeading Source)
    }

    if ($CloudUsers.Count -eq 0 -and $GroupIds.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason (
            'No cloud-only user or role-assignable group holds the Global Administrator role, so there is ' +
            'nothing to protect.' + $Notes
        )
        return $null
    }

    $Rows = [System.Collections.Generic.List[object]]::new()
    foreach ($User in $CloudUsers) {
        $Rows.Add((Get-MtEntraHardDeletionObjectStatus -Configured ([pscustomobject]@{ Type = 'User'; Id = $User.id })))
    }
    foreach ($GroupId in $GroupIds) {
        $Rows.Add((Get-MtEntraHardDeletionObjectStatus -Configured ([pscustomobject]@{ Type = 'Group'; Id = $GroupId })))
    }

    $Failing = @($Rows | Where-Object { $_.Status -ne 'Protected' })
    if ($Failing.Count -gt 0) {
        $Result = "$($Failing.Count) of $($Rows.Count) cloud-only Global Administrator(s) or role-assignable " +
            "group(s) do not have Hard Deletion Protection enabled.`n`n" +
            (Format-MtEntraHardDeletionTable -InputObject $Failing -StateProperty Status -StateHeading Status)
        Add-MtTestResultDetail -Result ($Result + $Notes)
        return $false
    }

    Add-MtTestResultDetail -Result (
        "Well done. All $($Rows.Count) cloud-only Global Administrator(s) and role-assignable group(s) have " +
        'Hard Deletion Protection enabled.' + $Notes
    )
    return $true
}
