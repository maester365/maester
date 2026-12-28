function Read-MtBackupObject {
    <#
    .SYNOPSIS
    Internal: Reads one object envelope from the backup store, as JSON text.

    .DESCRIPTION
    The seam to store.ReadObject(string sha256).

    .EXAMPLE
    Read-MtBackupObject -Store $store -Sha256 $ref.Sha256

    Returns the envelope's JSON.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The SHA-256 the envelope is stored under.
        [Parameter(Mandatory)]
        [string] $Sha256
    )

    return $Store.ReadObject($Sha256)
}
