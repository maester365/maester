function Get-MtBackupPreviousType {
    <#
    .SYNOPSIS
    Internal: Finds how the last snapshot that read a type stored its objects, for the changes Backup-MtTenant counts as it runs.

    .DESCRIPTION
    Looks through the tenant's snapshots, newest first, for the last one whose manifest lists the type as read (any
    status but skipped), and returns the contentHash of each of its objects by key. Backup-MtTenant compares each
    object it writes with them (New-MtBackupChangeCounter): added, changed or unchanged, and removed for an object
    the earlier snapshot has and this run does not.

    The objects are compared only when that snapshot read the type in full (complete or partial, as Compare-MtBackup
    compares them) and in the same scope as this run (-CloudUsersAndGroupsOnly). Otherwise Hashes is $null and Reason
    says why: first backup (no snapshot read the type), another scope, or the status the type had.

    Manifests are read with Read-MtBackupManifest and kept in ManifestCache, which Backup-MtTenant shares with
    Get-MtBackupDeltaBase, so a run reads each manifest once. Only the newest -Limit snapshots are looked at.

    Returns SnapshotId, Hashes (a dictionary of key to contentHash, or $null) and Reason ($null when compared).

    .EXAMPLE
    Get-MtBackupPreviousType -Store $store -TenantId $tenantId -Type 'entra/user' -Scope all -ManifestCache @{}

    Returns the contentHash of each user in the last snapshot that backed up the users.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The tenant the run backs up.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The catalogue type.
        [Parameter(Mandatory)]
        [string] $Type,

        # The scope this run reads the type in: all, or cloudOnly (-CloudUsersAndGroupsOnly).
        [Parameter()]
        [ValidateSet('all', 'cloudOnly')]
        [string] $Scope = 'all',

        # The tenant's snapshot ids, oldest first (Get-MtBackupSnapshot). Read from the store when not given.
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]] $SnapshotId,

        # Manifests already read in this run, by snapshot id.
        [Parameter()]
        [hashtable] $ManifestCache = @{},

        # How many of the newest snapshots to look at.
        [Parameter()]
        [int] $Limit = 20
    )

    $result = { param($Id, $Hashes, $Reason) [pscustomobject]@{ SnapshotId = $Id; Hashes = $Hashes; Reason = $Reason } }
    if (-not $PSBoundParameters.ContainsKey('SnapshotId')) { [string[]] $SnapshotId = @(Get-MtBackupSnapshot -Store $Store -TenantId $TenantId) }
    $looked = 0
    for ($i = $SnapshotId.Count - 1; $i -ge 0 -and $looked -lt $Limit; $i--) {
        $id = $SnapshotId[$i]
        $looked++
        $manifest = $ManifestCache[$id]
        if ($null -eq $manifest) {
            try {
                $manifest = Read-MtBackupManifest -Store $Store -SnapshotId $id
            } catch {
                Write-Verbose "Backup: snapshot $id could not be read ($($_.Exception.Message)). Its objects are not compared."
                continue
            }
            $ManifestCache[$id] = $manifest
        }
        if ([string]$manifest.tenantId -ne $TenantId) { continue }
        $record = @($manifest.types | Where-Object { [string]$_.type -eq $Type })[0]
        if ($null -eq $record -or [string]$record.status -eq 'skipped') { continue }

        $status = [string]$record.status
        if ($status -notin 'complete', 'partial') { return & $result $id $null "the last snapshot that read it has it $status" }
        $recordScope = if ([string]$record.scope) { [string]$record.scope } else { 'all' }
        if ($recordScope -ne $Scope) { return & $result $id $null "the last snapshot that read it read it in another scope ($recordScope)" }
        $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
        foreach ($ref in @($record.objects)) { if ($ref) { $hashes[[string]$ref.key] = [string]$ref.contentHash } }
        return & $result $id $hashes $null
    }
    return & $result $null $null 'first backup'
}
