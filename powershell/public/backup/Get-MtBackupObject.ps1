function Get-MtBackupObject {
    <#
    .SYNOPSIS
    Reads the stored configuration objects of a Maester Backup snapshot.

    .DESCRIPTION
    Get-MtBackupObject returns the objects a snapshot holds, with their content: one row per object with its type,
    key, name, the SHA-256 it is stored under, its content hash, the object itself (the API's own JSON with its
    children merged in, parsed into an object) and the envelope's $maester header (Metadata).

    With -Raw, each row holds the stored file's JSON text (Json), byte for byte as it is in the store, instead of the
    parsed Object and Metadata.

    Without -SnapshotId, the latest snapshot of the connected tenant is read (or, when not connected, of the only
    tenant in the store). Filter with -Type and -Name (both take wildcards) and -Key.

    Rows of Get-MtBackup -SnapshotId and of Compare-MtBackup can be piped in. A Compare-MtBackup row returns the
    object as it is in the newer snapshot (To), or, for a Removed object, as it was in the older one (From). A
    NotCompared row names no object and returns nothing.

    .EXAMPLE
    Get-MtBackupObject -Type 'entra/conditional-access-policy' | Select-Object Name, @{ n = 'State'; e = { $_.Object.state } }

    Shows the state of each Conditional Access policy in the latest snapshot of the connected tenant.

    .EXAMPLE
    Get-MtBackupObject -SnapshotId '20261220T014500Z_fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/*' -Name 'Block*'

    Returns the Entra objects of that snapshot whose name starts with Block.

    .EXAMPLE
    (Get-MtBackupObject -Type 'entra/named-location-policy' -Key 'fa4efa4e-0000-4000-8000-00000000b001' -Raw).Json | Set-Content ./named-location.json

    Writes one stored object, as it is in the store, to a file.

    .EXAMPLE
    Compare-MtBackup | Where-Object Change -eq 'Changed' | Get-MtBackupObject

    Returns the newer version of each object that changed between the last two snapshots.

    .LINK
    https://maester.dev/docs/commands/Get-MtBackupObject
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # The snapshot to read. Defaults to the latest snapshot of the connected tenant, or of the only tenant in the store when not connected.
        [Parameter(ValueFromPipelineByPropertyName)]
        [Alias('To')]
        [string] $SnapshotId,

        # Only the objects of these types, such as entra/conditional-access-policy. Wildcards are allowed.
        [Parameter(ValueFromPipelineByPropertyName)]
        [string[]] $Type,

        # Only the objects with these keys (exact, not case-sensitive).
        [Parameter(ValueFromPipelineByPropertyName)]
        [string[]] $Key,

        # Only the objects whose name matches. Wildcards are allowed.
        [Parameter()]
        [string[]] $Name,

        # Return the stored JSON text of each object (Json) instead of the parsed Object and Metadata.
        [Parameter()]
        [switch] $Raw,

        # From a piped Compare-MtBackup row: the older snapshot, read for a Removed object.
        [Parameter(ValueFromPipelineByPropertyName, DontShow)]
        [string] $From,

        # From a piped Compare-MtBackup row: the kind of change.
        [Parameter(ValueFromPipelineByPropertyName, DontShow)]
        [string] $Change
    )

    begin {
        $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            throw "There is no backup store in '$root'. Run Backup-MtTenant -Path '$Path' to create one."
        }
        Write-Verbose "Reading the backup store in '$root'."
        $store = Get-MtBackupStore -Path $root
        $manifests = @{}
        $latest = $null
    }

    process {
        if ($Change) {
            # A NotCompared row is a whole type that was not compared: it names no object, so it is not read as one.
            if ([string]::IsNullOrEmpty(($Key | Where-Object { $_ }) -join '')) {
                Write-Verbose "Skipping the $Change row of $Type, which names no object."
                return
            }
        }

        # A removed object is only in the older snapshot of the row.
        $id = if ($Change -eq 'Removed' -and $From) { $From } else { $SnapshotId }
        if (-not $id) {
            if (-not $latest) {
                $context = Get-MgContext
                $tenantId = if ($context -and $context.TenantId) {
                    [string]$context.TenantId
                } else {
                    # Not connected: a store that holds one tenant needs no connection to say which.
                    $tenants = @(Get-MtBackupSnapshot -Store $store | ForEach-Object { if ("$_" -match '_(.+)$') { $Matches[1] } } | Sort-Object -Unique)
                    if ($tenants.Count -ne 1) {
                        throw 'Name the snapshot to read with -SnapshotId, or connect to the tenant (Connect-Maester) to read its latest snapshot.'
                    }
                    $tenants[0]
                }
                $latest = @(Get-MtBackupSnapshot -Store $store -TenantId $tenantId) | Select-Object -Last 1
                if (-not $latest) { throw "The backup store in '$root' has no snapshot of tenant $tenantId." }
            }
            $id = $latest
        }

        if (-not $manifests.ContainsKey($id)) {
            # The engine checks the snapshot id before it builds a path from it.
            $manifests[$id] = Read-MtBackupManifest -Store $store -SnapshotId $id
        }
        $manifest = $manifests[$id]

        foreach ($typeRecord in @($manifest.types)) {
            if ($null -eq $typeRecord) { continue }
            $typeName = [string]$typeRecord.type
            if ($Type -and -not ($Type | Where-Object { $typeName -like $_ })) { continue }
            foreach ($object in @($typeRecord.objects | Where-Object { $_ })) {
                $objectKey = [string]$object.key
                $objectName = [string]$object.name
                if ($Key -and $Key -notcontains $objectKey) { continue }
                if ($Name -and -not ($Name | Where-Object { $objectName -like $_ })) { continue }

                # The engine checks that the SHA-256 is 64 hex characters before it builds the object's path.
                $json = Read-MtBackupObject -Store $store -Sha256 ([string]$object.sha256)
                $row = [ordered]@{
                    PSTypeName  = 'Maester.BackupObjectContent'
                    SnapshotId  = $id
                    Type        = $typeName
                    Key         = $objectKey
                    Name        = $objectName
                    Sha256      = [string]$object.sha256
                    ContentHash = [string]$object.contentHash
                }
                if ($Raw) {
                    $row.Json = $json
                    [pscustomobject]$row
                    continue
                }

                try {
                    $envelope = ConvertFrom-Json -InputObject $json -Depth 100 -ErrorAction Stop
                } catch {
                    # API JSON can hold names that differ only in case, which a PSCustomObject cannot.
                    $envelope = ConvertFrom-Json -InputObject $json -Depth 100 -AsHashtable
                }
                $metadata = if ($envelope -is [System.Collections.IDictionary]) { $envelope['$maester'] } else { $envelope.'$maester' }
                $content = if ($envelope -is [System.Collections.IDictionary]) { $envelope['object'] } else { $envelope.object }
                if ($metadata -and (([string]$metadata.type -ne $typeName) -or ([string]$metadata.key -ne $objectKey))) {
                    Write-Error "The object stored under $($object.sha256) is $($metadata.type) '$($metadata.key)', but snapshot $id lists it as $typeName '$objectKey'. The store may have been changed by hand."
                    continue
                }
                $row.Object = $content
                $row.Metadata = $metadata
                [pscustomobject]$row
            }
        }
    }
}
