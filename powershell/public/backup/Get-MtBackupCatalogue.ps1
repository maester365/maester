function Get-MtBackupCatalogue {
    <#
    .SYNOPSIS
    Lists the resource types that Maester Backup knows how to read: the backup catalogue.

    .DESCRIPTION
    The catalogue holds one entry per configuration resource type, such as Conditional Access policies or Intune
    device configurations: where it is read from (the Graph path, API version, $select, $expand and the child reads
    made for each object), the property that identifies an object, the properties left out of change detection
    (volatile) or replaced before they are written (redact), the read permissions it needs and hints for a restore.

    Backup-MtTenant reads the entries that are enabled. Exchange Online, Security & Compliance and Teams entries are
    read over REST when the session has a token for the service; SharePoint entries are listed but not enabled yet.

    The catalogue is a folder of JSON files in the module, assets/backup/catalogue/<service>/<name>.json.

    .EXAMPLE
    Get-MtBackupCatalogue

    Lists every entry of the catalogue.

    .EXAMPLE
    Get-MtBackupCatalogue -Service entra | Where-Object enabled

    Lists the Entra types that Backup-MtTenant reads.

    .EXAMPLE
    Get-MtBackupCatalogue -Type 'intune/device-*' | Select-Object type, displayName, permissions

    Shows the Intune device types and the permissions each one needs.

    .LINK
    https://maester.dev/docs/commands/Get-MtBackupCatalogue
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Only the entries of these services, such as entra or intune. Wildcards are allowed.
        [Parameter()]
        [string[]] $Service,

        # Only these types, such as entra/conditional-access-policy. Wildcards are allowed.
        [Parameter()]
        [string[]] $Type,

        # The folder of the catalogue. Defaults to the catalogue that ships with the module; used by Maester's tests.
        [Parameter(DontShow)]
        [string] $CataloguePath
    )

    if (-not $CataloguePath) {
        $CataloguePath = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/backup/catalogue'
    }
    if (-not (Test-Path -LiteralPath $CataloguePath -PathType Container)) {
        Write-Warning "The backup catalogue folder '$CataloguePath' does not exist."
        return
    }

    Write-Verbose "Reading the backup catalogue in '$CataloguePath'."
    $files = @(Get-ChildItem -LiteralPath $CataloguePath -Filter '*.json' -File -Recurse)
    [string[]] $paths = @($files.FullName)
    [System.Array]::Sort($paths, [System.StringComparer]::Ordinal)

    $entries = foreach ($file in $paths) {
        try {
            $entry = Get-Content -LiteralPath $file -Raw -Encoding utf8 | ConvertFrom-Json -Depth 100 -ErrorAction Stop
        } catch {
            Write-Error "The backup catalogue file '$file' is not valid JSON: $($_.Exception.Message)"
            continue
        }
        if (-not $entry.type) {
            Write-Error "The backup catalogue file '$file' has no type."
            continue
        }
        if ($Service -and -not ($Service | Where-Object { [string]$entry.service -like $_ })) { continue }
        if ($Type -and -not ($Type | Where-Object { [string]$entry.type -like $_ })) { continue }
        $entry.PSObject.TypeNames.Insert(0, 'Maester.BackupCatalogueEntry')
        $entry
    }
    $entries | Sort-Object -Property { [string]$_.type }
}
