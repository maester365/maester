function Backup-MtTenant {
    <#
    .SYNOPSIS
    Backs up the configuration of the connected tenant to a folder, as a versioned snapshot of JSON objects.

    .DESCRIPTION
    Backup-MtTenant reads every enabled entry of the backup catalogue (Get-MtBackupCatalogue) from Microsoft Graph
    and writes one snapshot to the backup store in -Path. It backs up configuration, such as policies and settings,
    not data such as mail or files.

    Reads go through Invoke-MtGraphRequest, so they share Maester's session cache, batching, paging and throttling
    retries. The child reads of a type (such as the assignments of every device configuration) are batched across
    all its objects, twenty to a request.

    Each object is stored once, under the SHA-256 of its content, so an object that has not changed since the last
    snapshot takes no new space. The snapshot's manifest, written last, lists every object of the run, and every
    type that could not be read in full as a gap: a type that needs a permission the connection lacks (forbidden), a
    feature the tenant has no licence for (notLicensed), or a read that failed. A gap never stops the run.

    The store is a folder: maester-backup.json, objects/, snapshots/ and locks/. A run holds the tenant's lock while it
    writes, so two runs for the same tenant cannot write at once.

    The large data sets of the directory tier (users, groups with their members and owners, service principals with
    their owners and app role assignments, app registrations, devices and delegated permission grants) are read only
    with -IncludeDirectory. Without it they are listed in the manifest as skipped, so a comparison with a snapshot that
    has them reports them as not compared, not every user as removed.

    Backup-MtTenant needs a Microsoft Graph connection (Connect-Maester) with the read permissions the catalogue
    entries list (Get-MtGraphScope -Backup). Use -WhatIf to see what would be read without reading or writing anything.

    .EXAMPLE
    Connect-Maester
    Backup-MtTenant

    Backs up every enabled type to ./maester-backup and returns the snapshot summary.

    .EXAMPLE
    Backup-MtTenant -Path D:\Backups\contoso -Service entra

    Backs up the Entra types only.

    .EXAMPLE
    Backup-MtTenant -Type 'entra/conditional-access-policy', 'entra/named-location' -WhatIf

    Lists the Graph reads that would back up Conditional Access policies and named locations.

    .EXAMPLE
    Backup-MtTenant -IncludeDirectory

    Backs up the configuration and the large data sets of the directory tier: users, groups and their members and
    owners, service principals, app registrations, devices and delegated permission grants.

    .EXAMPLE
    $snapshot = Backup-MtTenant
    $snapshot.Gaps | Format-Table type, key, reason, detail

    Shows what could not be backed up, and why.

    .LINK
    https://maester.dev/docs/commands/Backup-MtTenant
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. It is created when it does not exist. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # Only these types, such as entra/conditional-access-policy. Wildcards are allowed.
        [Parameter()]
        [string[]] $Type,

        # Only the types of these services, such as entra or intune. Wildcards are allowed.
        [Parameter()]
        [string[]] $Service,

        # Also read the large data sets of the directory tier: users, groups with their members and owners, service
        # principals, app registrations, devices and delegated permission grants. Off by default; without it those
        # types are listed in the manifest as skipped.
        [Parameter()]
        [switch] $IncludeDirectory,

        # The folder of the catalogue. Defaults to the catalogue that ships with the module; used by Maester's tests.
        [Parameter(DontShow)]
        [string] $CataloguePath
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $catalogueParameters = @{}
    if ($CataloguePath) { $catalogueParameters.CataloguePath = $CataloguePath }
    $catalogue = @(Get-MtBackupCatalogue @catalogueParameters)

    foreach ($pattern in @($Type)) {
        if ($pattern -and -not ($catalogue | Where-Object { [string]$_.type -like $pattern })) {
            throw "The backup catalogue has no type '$pattern'. Get-MtBackupCatalogue lists the types."
        }
    }

    $selected = [System.Collections.Generic.List[object]]::new()
    $skipped = [System.Collections.Generic.List[object]]::new()
    $directorySkipped = 0
    foreach ($entry in $catalogue) {
        $isSelected = (-not $Type -or ($Type | Where-Object { [string]$entry.type -like $_ })) -and
        (-not $Service -or ($Service | Where-Object { [string]$entry.service -like $_ }))
        # A directory-tier entry (a large data set) is read only when the run includes the directory tier.
        $isDirectory = [string]$entry.tier -eq 'directory'
        if ($isSelected -and $entry.enabled -eq $true -and [string]$entry.source.kind -eq 'graph' -and ($IncludeDirectory -or -not $isDirectory)) {
            $selected.Add($entry)
        } else {
            if ($isSelected -and $entry.enabled -eq $true) {
                if ([string]$entry.source.kind -ne 'graph') {
                    Write-Verbose "Backup: $($entry.type) is read with a $($entry.source.kind) source, which Backup-MtTenant does not run yet. It is skipped."
                } elseif ($isDirectory) {
                    $directorySkipped++
                    Write-Verbose "Backup: $($entry.type) is a large data set of the directory tier, read only with -IncludeDirectory. It is skipped."
                }
            }
            $skipped.Add($entry)
        }
    }

    if ($selected.Count -eq 0) {
        if ($directorySkipped -gt 0) {
            Write-Warning 'The types that match the -Type and -Service given are large data sets of the directory tier, which are read only with -IncludeDirectory. Nothing was backed up.'
        } else {
            Write-Warning 'No enabled backup catalogue entry matches the -Type and -Service given. Nothing was backed up.'
        }
        return
    }

    if ($WhatIfPreference) {
        foreach ($entry in $selected) {
            $source = $entry.source
            $apiVersion = if ($source.apiVersion) { $source.apiVersion } else { 'v1.0' }
            $sourceKeys = @($source.keys | Where-Object { $_ })
            $target = if ($sourceKeys) { "GET $apiVersion$($source.path)/{key} for each of $($sourceKeys.Count) keys" } else { "GET $apiVersion$($source.path)" }
            if ([string]$entry.tier -eq 'directory') { $target = "$target (large data set, paged)" }
            foreach ($child in @($entry.children | Where-Object { $_ })) {
                $childVersion = if ($child.apiVersion) { $child.apiVersion } else { $apiVersion }
                $target += ", then GET $childVersion$($child.path) for each object"
            }
            $null = $PSCmdlet.ShouldProcess($target, "Read $($entry.type)")
        }
        $null = $PSCmdlet.ShouldProcess($root, "Write a snapshot of $($selected.Count) type(s) to the backup store")
        return
    }
    if (-not $PSCmdlet.ShouldProcess($root, "Write a snapshot of $($selected.Count) type(s) to the backup store")) { return }

    if (-not (Test-MtConnection -Service Graph)) {
        throw "Not connected to Microsoft Graph. Run 'Connect-Maester' first. For more information, use 'Get-Help Connect-Maester'."
    }
    $tenantId = [string](Get-MgContext).TenantId
    if ([string]::IsNullOrEmpty($tenantId)) { throw 'The Microsoft Graph connection does not name a tenant.' }

    $store = Get-MtBackupStore -Path $root
    $lock = Enter-MtBackupStoreLock -Store $store -TenantId $tenantId
    try {
        $invariant = [cultureinfo]::InvariantCulture
        # The id names the second the run starts in, so it is chosen inside the lock: a run that finished in this
        # same second has written its manifest by now, and this run waits for the next second rather than reuse its id.
        $tenantId = $tenantId.ToLowerInvariant()
        $startedAt = [datetime]::UtcNow
        $snapshotId = '{0}_{1}' -f $startedAt.ToString('yyyyMMddTHHmmssZ', $invariant), $tenantId
        for ($attempt = 1; Test-MtBackupSnapshot -Store $store -SnapshotId $snapshotId; $attempt++) {
            if ($attempt -gt 5) { throw "The backup store already has snapshot '$snapshotId', and no free snapshot id was found." }
            Write-Verbose "Backup: the store already has snapshot $snapshotId. Waiting for the next second."
            Start-Sleep -Milliseconds ([Math]::Max(1, 1001 - $startedAt.Millisecond))
            $startedAt = [datetime]::UtcNow
            $snapshotId = '{0}_{1}' -f $startedAt.ToString('yyyyMMddTHHmmssZ', $invariant), $tenantId
        }
        $typeRecords = [System.Collections.Generic.List[object]]::new()
        $gaps = [System.Collections.Generic.List[object]]::new()
        $objectCount = 0

        for ($i = 0; $i -lt $selected.Count; $i++) {
            $entry = $selected[$i]
            $typeName = [string]$entry.type
            Write-Progress -Activity 'Backing up the tenant configuration' -Status "$typeName ($($i + 1) of $($selected.Count))" -PercentComplete ([int](100 * $i / $selected.Count))
            try {
                $read = Read-MtBackupType -Entry $entry
            } catch {
                $read = [pscustomobject]@{ Type = $typeName; Status = 'failed'; Objects = @(); Gaps = @([ordered]@{ type = $typeName; key = $null; reason = 'failed'; detail = $_.Exception.Message }) }
            }

            $refs = [System.Collections.Generic.List[object]]::new()
            foreach ($object in $read.Objects) {
                $json = ConvertTo-MtBackupJson -InputObject $object.Value
                # Written once, so the parsed object is let go now: a large data set is not held twice.
                $object.Value = $null
                $json = Protect-MtBackupJson -Json $json -PropertyName ([string[]]@($entry.redact | Where-Object { $_ }))
                $apiVersion = if ($entry.source.apiVersion) { [string]$entry.source.apiVersion } else { 'v1.0' }
                $ref = Write-MtBackupObject -Store $store -Type $typeName -ApiVersion $apiVersion -Source ([string]$entry.source.path) `
                    -Key $object.Key -Name $object.Name -ObjectJson $json -VolatileProperty ([string[]]@($entry.volatile | Where-Object { $_ }))
                $refs.Add([ordered]@{ key = [string]$ref.Key; name = [string]$ref.Name; sha256 = [string]$ref.Sha256; contentHash = [string]$ref.ContentHash })
            }
            $refs.Sort([System.Comparison[object]] { param($left, $right) [string]::CompareOrdinal($left.key, $right.key) })
            $objectCount += $refs.Count
            foreach ($gap in @($read.Gaps)) { $gaps.Add($gap) }
            $typeRecords.Add([ordered]@{ type = $typeName; status = [string]$read.Status; count = $refs.Count; objects = [object[]]$refs.ToArray() })
            $read = $null
        }
        foreach ($entry in $skipped) {
            $typeRecords.Add([ordered]@{ type = [string]$entry.type; status = 'skipped'; count = 0; objects = @() })
        }
        $typeRecords.Sort([System.Comparison[object]] { param($left, $right) [string]::CompareOrdinal($left.type, $right.type) })
        $status = if (@($typeRecords | Where-Object { $_.status -notin 'complete', 'skipped', 'notLicensed' }).Count -eq 0) { 'complete' } else { 'partial' }
        $completedAt = [datetime]::UtcNow
        $manifest = [ordered]@{
            formatVersion    = '1.0.0'
            snapshotId       = $snapshotId
            tenantId         = $tenantId
            startedAt        = $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
            completedAt      = $completedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
            maesterVersion   = [string](Get-MtModuleVersion)
            status           = $status
            # Whether the run read the large data sets of the directory tier; without them they are listed as skipped.
            includeDirectory = [bool]$IncludeDirectory
            types            = [object[]]$typeRecords.ToArray()
            gaps             = [object[]]@($gaps)
        }
        $manifestPath = Write-MtBackupManifest -Store $store -ManifestJson (ConvertTo-Json -InputObject $manifest -Depth 20 -Compress)
    } finally {
        Write-Progress -Activity 'Backing up the tenant configuration' -Completed
        if ($lock) { $lock.Dispose() }
    }

    [pscustomobject]@{
        PSTypeName       = 'Maester.BackupSnapshotSummary'
        SnapshotId       = $snapshotId
        TenantId         = $tenantId
        Path             = $root
        ManifestPath     = $manifestPath
        Status           = $status
        IncludeDirectory = [bool]$IncludeDirectory
        Types            = @($typeRecords | Where-Object { $_.status -ne 'skipped' }).Count
        Objects          = $objectCount
        Gaps             = [object[]]@($gaps | ForEach-Object { [pscustomobject]$_ })
    }
}
