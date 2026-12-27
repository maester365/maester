function Assert-MtBackupEngine {
    <#
    .SYNOPSIS
    Internal: Throws a clear error when the engine's backup types (Maester.Engine.Backup) are not loaded.

    .DESCRIPTION
    The backup store, canonical JSON and diff live in Maester.Engine.dll (namespace Maester.Engine.Backup). Every
    seam function calls this first, so a module built with an older engine fails with one message that says what is
    missing, not with "Unable to find type".

    .EXAMPLE
    Assert-MtBackupEngine

    Returns nothing when the engine has the backup types, and throws otherwise.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    if (-not ('Maester.Engine.Backup.MtBackupStore' -as [type])) {
        throw 'Maester Backup needs the backup types of Maester.Engine.dll (Maester.Engine.Backup.MtBackupStore), which are not loaded. Rebuild the engine with ./build/Build-MaesterEngine.ps1 and import the module again.'
    }
}
