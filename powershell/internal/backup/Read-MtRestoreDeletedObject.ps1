function Read-MtRestoreDeletedObject {
    <#
    .SYNOPSIS
    Internal: Reads the soft-deleted copy of an object from the recycle bin its restore recipe names, without any cache.

    .DESCRIPTION
    Returns the deleted object's JSON text, or nothing when there is no deleted copy or it cannot be read (Graph lets
    only a signed-in admin read the Conditional Access recycle bin, for example).

    .EXAMPLE
    Read-MtRestoreDeletedObject -Recipe $recipes['entra/conditional-access-policy'] -Key 'fa4efa4e-0000-4000-8000-00000000c001'

    Returns the deleted policy, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The restore recipe of the object's type.
        [Parameter(Mandatory)]
        [object] $Recipe,

        # The object's key.
        [Parameter(Mandatory)]
        [string] $Key,

        # The properties to read: the catalogue entry's $select, so the copy compares with the backup.
        [Parameter()]
        [string[]] $Select
    )

    if (-not $Recipe.Undelete) { return }
    $path = $Recipe.Undelete.GetPath.Replace('{id}', [uri]::EscapeDataString($Key))
    try {
        $uri = "$($Recipe.ApiVersion)/$($path.TrimStart('/'))"
        if ($Select) { $uri += '?$select=' + ($Select -join ',') }
        $json = Invoke-MtGraphTransport -Method GET -Uri $uri -OutputType Json
    } catch {
        $info = Get-MtBackupGraphError -ErrorRecord $_
        if ($info.Status -ne 404) { Write-Verbose "Restore: could not read the deleted copy of $($Recipe.Type) $Key ($($info.Detail))." }
        return
    }
    if ([string]::IsNullOrWhiteSpace($json)) { return }
    return [string]$json
}
