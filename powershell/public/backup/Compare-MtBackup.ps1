function Compare-MtBackup {
    <#
    .SYNOPSIS
    Shows what changed in a tenant's configuration between two Maester Backup snapshots.

    .DESCRIPTION
    Compare-MtBackup returns one row per object that was added, removed or changed between two snapshots, with the
    JSON paths of the values that changed. Properties the catalogue marks as volatile, such as modifiedDateTime, are
    not reported as changes.

    Only the objects of a type that was read in full in both snapshots (status complete or partial) are compared. A
    type that could not be read in one of them (failed, forbidden or notLicensed), or that one run did not back up
    (skipped, such as a run with -Service), gives one row with the change NotCompared and the two statuses in
    Detail, such as "complete → forbidden", instead of listing every object as removed or added. A type that
    neither snapshot backed up, or whose status is the same in both (an unchanged gap), gives no row.

    Without -From and -To, it compares the last two snapshots of the connected tenant (or, when not connected, of the only tenant in the store). With -To alone, it compares
    that snapshot with the one before it; with -From alone, it compares that snapshot with the latest one of the
    same tenant.

    .EXAMPLE
    Compare-MtBackup

    Shows what changed between the last two snapshots of the connected tenant in ./maester-backup.

    .EXAMPLE
    Compare-MtBackup -From '20261220T014500Z_fa4efa4e-0000-4000-8000-000000000000' -To '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000'

    Shows what changed between the two snapshots.

    .EXAMPLE
    Compare-MtBackup | Where-Object Change -eq 'NotCompared' | Format-Table Type, Detail

    Lists the types that were not compared, with their status in each snapshot (such as complete → forbidden).

    .EXAMPLE
    Compare-MtBackup | Where-Object Type -like 'entra/*' | Format-Table Change, Type, Name, Paths

    Shows the Entra changes since the previous snapshot.

    .LINK
    https://maester.dev/docs/commands/Compare-MtBackup
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # The older snapshot.
        [Parameter()]
        [string] $From,

        # The newer snapshot.
        [Parameter()]
        [string] $To
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "There is no backup store in '$root'. Run Backup-MtTenant -Path '$Path' to create one."
    }
    $store = Get-MtBackupStore -Path $root

    if (-not $From -or -not $To) {
        # The tenant of the snapshot that was named, or of the connection.
        $known = if ($To) { $To } else { $From }
        $tenantId = if ($known -and $known -match '_(.+)$') {
            $Matches[1]
        } else {
            $context = Get-MgContext
            if ($context -and $context.TenantId) {
                [string]$context.TenantId
            } else {
                # Not connected: a store that holds one tenant needs no connection to say which.
                $tenants = @(Get-MtBackupSnapshot -Store $store | ForEach-Object { if ("$_" -match '_(.+)$') { $Matches[1] } } | Sort-Object -Unique)
                if ($tenants.Count -ne 1) {
                    throw 'Name the snapshots to compare with -From and -To, or connect to the tenant (Connect-Maester) to compare its last two snapshots.'
                }
                $tenants[0]
            }
        }
        $snapshots = @(Get-MtBackupSnapshot -Store $store -TenantId $tenantId)
        if ($To) {
            $index = [array]::IndexOf([string[]]$snapshots, $To)
            if ($index -lt 0) { throw "The backup store has no snapshot '$To'." }
            if ($index -eq 0) { throw "Snapshot '$To' is the first snapshot of tenant $tenantId; there is none before it to compare with." }
            $From = $snapshots[$index - 1]
        } elseif ($From) {
            $To = $snapshots[-1]
            if ($To -eq $From) { throw "Snapshot '$From' is the latest snapshot of tenant $tenantId; there is none after it to compare with." }
        } else {
            if ($snapshots.Count -lt 2) {
                throw "The backup store has $($snapshots.Count) snapshot(s) of tenant $tenantId. Compare needs two: run Backup-MtTenant again."
            }
            $From = $snapshots[-2]
            $To = $snapshots[-1]
        }
    }

    Write-Verbose "Comparing backup snapshot $From with $To in '$root'."
    foreach ($change in @(Compare-MtBackupSnapshot -Store $store -From $From -To $To)) {
        if ($null -eq $change) { continue }
        [pscustomobject]@{
            PSTypeName = 'Maester.BackupChange'
            Change     = [string]$change.Change
            Type       = [string]$change.Type
            Key        = [string]$change.Key
            Name       = [string]$change.Name
            Paths      = [string[]]@($change.Paths | Where-Object { $_ })
            Detail     = [string]$change.Detail
            FromStatus = [string]$change.FromStatus
            ToStatus   = [string]$change.ToStatus
            From       = $From
            To         = $To
        }
    }
}
