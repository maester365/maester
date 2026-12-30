function Write-MtRestoreEvalSnapshot {
    <#
    .SYNOPSIS
    Internal: Writes a backup snapshot that holds only the objects given, for a restore eval to plan from.

    .DESCRIPTION
    Invoke-MtRestoreEval and the offline check of the scenarios it generates back up only their own test objects, so
    they write the snapshot directly: each object is stored with its catalogue entry's API version, path and volatile
    properties, as Backup-MtTenant stores it, and the manifest lists the types as complete. Returns the snapshot id.

    .EXAMPLE
    Write-MtRestoreEvalSnapshot -Path ./eval/store -TenantId $tenantId -Object @{ type = 'entra/group'; key = $id; json = $json }

    Writes a snapshot of one group and returns its id.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        # The folder of the backup store; it is created when missing.
        [Parameter(Mandatory)]
        [string] $Path,

        # The tenant the objects were read from.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The objects: each with type, key and json (the object as Read-MtRestoreLiveObject returns it).
        [Parameter(Mandatory)]
        [object[]] $Object,

        # When the snapshot was taken; defaults to now.
        [Parameter()]
        [datetime] $At = [datetime]::UtcNow
    )

    Assert-MtBackupEngine
    if (-not $PSCmdlet.ShouldProcess($Path, 'Write a restore eval snapshot')) { return }
    $null = New-Item -Path $Path -ItemType Directory -Force
    $store = [Maester.Engine.Backup.MtBackupStore]::Open((Resolve-Path -LiteralPath $Path).Path)
    $catalogue = @{}
    foreach ($entry in @(Get-MtBackupCatalogue)) { $catalogue[[string]$entry.type] = $entry }
    $stamp = $At.ToUniversalTime()
    $id = '{0}_{1}' -f $stamp.ToString('yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture), $TenantId
    $types = foreach ($group in ($Object | Group-Object -Property { [string]$_.type })) {
        $entry = $catalogue[$group.Name]
        if (-not $entry) { throw "The backup catalogue has no entry for $($group.Name)." }
        $refs = foreach ($o in $group.Group) {
            $node = [string]$o.json | ConvertFrom-Json
            $name = if ($node.PSObject.Properties['displayName'] -and $node.displayName) { [string]$node.displayName } elseif ($node.PSObject.Properties['name'] -and $node.name -is [string] -and $node.name) { [string]$node.name } else { [string]$o.key }
            $store.WriteObject($group.Name, [string]$entry.source.apiVersion, [string]$entry.source.path, [string]$o.key, $name,
                [string]$o.json, [string[]]@($entry.volatile))
        }
        [ordered]@{
            type = $group.Name; status = 'complete'; count = @($refs).Count
            objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } })
        }
    }
    $time = $stamp.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    $null = $store.WriteManifest(([ordered]@{
                formatVersion = '1.0.0'; snapshotId = $id; tenantId = $TenantId; startedAt = $time; completedAt = $time
                maesterVersion = [string]$ExecutionContext.SessionState.Module.Version; status = 'partial'; types = @($types); gaps = @()
            } | ConvertTo-Json -Depth 20))
    return $id
}
