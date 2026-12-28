function Get-MtBackup {
    <#
    .SYNOPSIS
    Lists the snapshots in a Maester Backup store, or the objects of one snapshot.

    .DESCRIPTION
    Without -SnapshotId, Get-MtBackup returns one row per snapshot in the store, oldest first: when it was taken, for
    which tenant, whether it is complete, and how many types, objects and gaps it has. Use -TenantId to list the
    snapshots of one tenant.

    With -SnapshotId, it returns one row per object of that snapshot: its type, key, name, the SHA-256 it is stored
    under and its content hash. Two snapshots that hold an object with the same content hash hold the same
    configuration. With -Type alone, it returns the objects of the latest snapshot (of -TenantId, when given).

    .EXAMPLE
    Get-MtBackup

    Lists the snapshots in ./maester-backup.

    .EXAMPLE
    Get-MtBackup -Path D:\Backups\contoso -TenantId 'fa4efa4e-0000-4000-8000-000000000000'

    Lists the snapshots of one tenant.

    .EXAMPLE
    Get-MtBackup -SnapshotId '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/conditional-access-policy'

    Lists the Conditional Access policies of that snapshot.

    .LINK
    https://maester.dev/docs/commands/Get-MtBackup
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # Only the snapshots of this tenant.
        [Parameter()]
        [string] $TenantId,

        # Return the objects of this snapshot.
        [Parameter()]
        [string] $SnapshotId,

        # Only the objects of these types. Wildcards are allowed. Without -SnapshotId, the latest snapshot is used.
        [Parameter()]
        [string[]] $Type
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "There is no backup store in '$root'. Run Backup-MtTenant -Path '$Path' to create one."
    }
    Write-Verbose "Reading the backup store in '$root'."
    $store = Get-MtBackupStore -Path $root

    if (-not $SnapshotId -and -not $Type) {
        foreach ($id in @(Get-MtBackupSnapshot -Store $store -TenantId $TenantId)) {
            $manifest = Read-MtBackupManifest -Store $store -SnapshotId $id
            $types = @($manifest.types)
            [pscustomobject]@{
                PSTypeName              = 'Maester.BackupSnapshot'
                SnapshotId              = $id
                TenantId                = [string]$manifest.tenantId
                StartedAt               = $manifest.startedAt
                CompletedAt             = $manifest.completedAt
                Status                  = [string]$manifest.status
                # What the run selected (Backup-MtTenant -All, -Type, -Service): All, Config, or the -Type values.
                Selection               = Format-MtBackupSelection -Selection $manifest.selection
                # Whether the run left out the users and groups synced from on-premises AD (-CloudUsersAndGroupsOnly).
                CloudUsersAndGroupsOnly = [bool]$manifest.selection.cloudUsersAndGroupsOnly
                Types                   = @($types | Where-Object { $_.status -ne 'skipped' }).Count
                Objects                 = [int](($types | Measure-Object -Property count -Sum).Sum)
                Gaps                    = @($manifest.gaps).Where({ $null -ne $_ }).Count
                MaesterVersion          = [string]$manifest.maesterVersion
            }
        }
        return
    }

    if (-not $SnapshotId) {
        $SnapshotId = @(Get-MtBackupSnapshot -Store $store -TenantId $TenantId) | Select-Object -Last 1
        if (-not $SnapshotId) {
            Write-Warning "The backup store in '$root' has no snapshot$(if ($TenantId) { " of tenant $TenantId" })."
            return
        }
    }

    $manifest = Read-MtBackupManifest -Store $store -SnapshotId $SnapshotId
    foreach ($typeRecord in @($manifest.types)) {
        if ($Type -and -not ($Type | Where-Object { [string]$typeRecord.type -like $_ })) { continue }
        foreach ($object in @($typeRecord.objects | Where-Object { $_ })) {
            [pscustomobject]@{
                PSTypeName  = 'Maester.BackupObject'
                SnapshotId  = $SnapshotId
                Type        = [string]$typeRecord.type
                Key         = [string]$object.key
                Name        = [string]$object.name
                Sha256      = [string]$object.sha256
                ContentHash = [string]$object.contentHash
            }
        }
    }
}
