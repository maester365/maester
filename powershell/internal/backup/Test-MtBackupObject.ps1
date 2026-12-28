function Test-MtBackupObject {
    <#
    .SYNOPSIS
    Internal: Tells whether the backup store holds the object file with a SHA-256.

    .DESCRIPTION
    An incremental run of Backup-MtTenant lists the objects that did not change with the entries of the previous
    manifest, so the new snapshot points at files that are already in the store. The engine refuses a manifest that
    names a missing file, which would end the whole run; Read-MtBackupType asks here first, inside its incremental read,
    and reads the type in full when a file is missing (a store copied in part, or a file deleted).

    The store has no call for this, so the path is the one MtBackupStore writes an object to:
    objects/<first two hex digits>/<sha256>.json under its root. Text that is not a SHA-256 (64 lowercase hex digits)
    is never looked up and returns $false.

    .EXAMPLE
    Test-MtBackupObject -Store $store -Sha256 $ref.sha256

    Returns $true when the store has the object's file.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The SHA-256 the envelope is stored under.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Sha256
    )

    if ($Sha256 -cnotmatch '^[0-9a-f]{64}$') { return $false }
    $path = [System.IO.Path]::Combine([string]$Store.Root, 'objects', $Sha256.Substring(0, 2), "$Sha256.json")
    return [System.IO.File]::Exists($path)
}
