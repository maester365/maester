function Get-MtBackupDeltaBase {
    <#
    .SYNOPSIS
    Internal: Finds the snapshot an incremental backup run of a type starts from, with the delta link it kept.

    .DESCRIPTION
    Backup-MtTenant reads a type with source.delta.incremental only for what changed since the last snapshot that read
    it. That snapshot is the newest one of the tenant whose manifest lists the type as read (any status but skipped). It
    is a base only when all of these hold; otherwise the type is read in full, and Reason says why:

    - the type is complete in it (a partial or failed read is not carried forward);
    - its record has delta: the read kept a delta link, the fingerprint of the query (Get-MtBackupDeltaFingerprint)
      matches this run's, so the catalogue entry and the -CloudUsersAndGroupsOnly scope are the same, and its scope is
      the same as this run's;
    - the delta link passes Test-MtBackupDeltaLink (the entry's delta query on the connected Graph endpoint);
    - the full read the chain of incremental runs started from (baseline) is less than MaxAge old, and so is the
      snapshot: Graph keeps a directory delta token for seven days, and properties that Graph keeps outside the
      directory are not tracked by delta, so a full read comes at least that often.

    Manifests are read with Read-MtBackupManifest and kept in ManifestCache, so the types of one run read each once.
    The snapshot ids come from the store (Get-MtBackupSnapshot), never from the manifest's text.

    Returns Base ($null, or SnapshotId, Record (the manifest's type record), Link (the request Test-MtBackupDeltaLink
    gives) and Baseline) and Reason (why there is no base, or $null).

    .EXAMPLE
    Get-MtBackupDeltaBase -Store $store -TenantId $tenantId -Entry $entry -Scope all -Fingerprint $fingerprint -GraphEndpoint $graphEndpoint -ManifestCache @{}

    Returns the snapshot an incremental read of the entry starts from, or why there is none.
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

        # The catalogue entry.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The scope this run reads the type in: all, or cloudOnly (-CloudUsersAndGroupsOnly).
        [Parameter(Mandatory)]
        [ValidateSet('all', 'cloudOnly')]
        [string] $Scope,

        # The fingerprint of this run's delta query (Get-MtBackupDeltaFingerprint).
        [Parameter(Mandatory)]
        [string] $Fingerprint,

        # The connected Graph endpoint, which the delta link must name, as Get-MgEnvironment gives it for the
        # connection. Backup-MtTenant reads the type in full when it cannot resolve one, and never assumes a cloud.
        [Parameter(Mandatory)]
        [string] $GraphEndpoint,

        # Manifests already read in this run, by snapshot id.
        [Parameter()]
        [hashtable] $ManifestCache = @{},

        # How old the chain's full read and the snapshot may be.
        [Parameter()]
        [timespan] $MaxAge = [timespan]::FromDays(7),

        # The time to measure ages from (UTC). Defaults to now.
        [Parameter()]
        [datetime] $Now = [datetime]::UtcNow
    )

    $type = [string]$Entry.type
    $noBase = { param([string] $Reason) [pscustomobject]@{ Base = $null; Reason = $Reason } }
    $invariant = [cultureinfo]::InvariantCulture
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal

    [string[]] $snapshotIds = @(Get-MtBackupSnapshot -Store $Store -TenantId $TenantId)
    for ($i = $snapshotIds.Count - 1; $i -ge 0; $i--) {
        $snapshotId = $snapshotIds[$i]
        $taken = [datetime]::MinValue
        if ($snapshotId.Length -lt 16 -or -not [datetime]::TryParseExact($snapshotId.Substring(0, 16), 'yyyyMMddTHHmmssZ', $invariant, $styles, [ref] $taken)) { continue }
        if ($Now - $taken -gt $MaxAge) { return & $noBase "no snapshot in the last $($MaxAge.TotalDays) days read it" }

        $manifest = $ManifestCache[$snapshotId]
        if ($null -eq $manifest) {
            try {
                $manifest = Read-MtBackupManifest -Store $Store -SnapshotId $snapshotId
            } catch {
                Write-Verbose "Backup: snapshot $snapshotId could not be read ($($_.Exception.Message)). It is not a base for $type."
                continue
            }
            $ManifestCache[$snapshotId] = $manifest
        }
        if ([string]$manifest.tenantId -ne $TenantId) { continue }
        $record = @($manifest.types | Where-Object { [string]$_.type -eq $type })[0]
        if ($null -eq $record -or [string]$record.status -eq 'skipped') { continue }

        # The newest snapshot that read the type decides: an older one would miss what that run saw.
        if ([string]$record.status -ne 'complete') { return & $noBase "the last snapshot that read it ($snapshotId) has it $($record.status)" }
        $state = $record.delta
        if ($null -eq $state -or [string]::IsNullOrEmpty([string]$state.link)) { return & $noBase "the last snapshot that read it ($snapshotId) kept no delta link" }
        $recordScope = if ([string]$record.scope) { [string]$record.scope } else { 'all' }
        if ($recordScope -ne $Scope) { return & $noBase "the last snapshot that read it ($snapshotId) read it in another scope ($recordScope)" }
        if ([string]$state.fingerprint -ne $Fingerprint) { return & $noBase "the catalogue entry changed since the last snapshot that read it ($snapshotId)" }

        # ConvertFrom-Json gives an ISO date as a DateTime (UTC for a Z time); text is parsed as UTC.
        $baseline = [datetime]::MinValue
        if ($state.baseline -is [datetime]) {
            $baseline = if ($state.baseline.Kind -eq [System.DateTimeKind]::Local) { $state.baseline.ToUniversalTime() } else { [datetime]::SpecifyKind($state.baseline, [System.DateTimeKind]::Utc) }
        } elseif (-not [datetime]::TryParse([string]$state.baseline, $invariant, $styles, [ref] $baseline)) {
            return & $noBase "the last snapshot that read it ($snapshotId) has no baseline"
        }
        if ($Now - $baseline -gt $MaxAge) { return & $noBase "its last full read is more than $($MaxAge.TotalDays) days old" }

        $source = $Entry.source
        $apiVersion = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
        $link = Test-MtBackupDeltaLink -DeltaLink ([string]$state.link) -ApiVersion $apiVersion -Path ([string]$source.path) -GraphEndpoint $GraphEndpoint
        if ($null -eq $link) { return & $noBase "the delta link in snapshot $snapshotId is not the delta query of $type on $GraphEndpoint" }

        return [pscustomobject]@{
            Base   = [pscustomobject]@{
                SnapshotId = $snapshotId
                Record     = $record
                Link       = $link
                Baseline   = $baseline.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
            }
            Reason = $null
        }
    }
    return & $noBase 'no snapshot read it'
}
