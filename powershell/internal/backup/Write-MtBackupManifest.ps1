function Write-MtBackupManifest {
    <#
    .SYNOPSIS
    Internal: Writes a snapshot's manifest to the backup store and returns its path.

    .DESCRIPTION
    The seam to store.WriteManifest(string manifestJson). The manifest is written last: a snapshot is complete only
    once its manifest exists.

    .EXAMPLE
    Write-MtBackupManifest -Store $store -ManifestJson $json

    Writes the manifest and returns the path of the file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The manifest as JSON text.
        [Parameter(Mandatory)]
        [string] $ManifestJson
    )

    return $Store.WriteManifest($ManifestJson)
}
