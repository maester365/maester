function Get-MtBackupStore {
    <#
    .SYNOPSIS
    Internal: Opens the backup store in a folder, creating its layout when it is missing.

    .DESCRIPTION
    The seam to MtBackupStore.Open(string root). Every backup command opens its store through here, so a change to
    the engine's API is made in one place.

    .EXAMPLE
    $store = Get-MtBackupStore -Path ./maester-backup

    Opens (or creates) the store in ./maester-backup.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The full path of the store's root folder.
        [Parameter(Mandatory)]
        [string] $Path
    )

    Assert-MtBackupEngine
    return [Maester.Engine.Backup.MtBackupStore]::Open($Path)
}
