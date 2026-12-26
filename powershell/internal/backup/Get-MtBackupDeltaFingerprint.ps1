function Get-MtBackupDeltaFingerprint {
    <#
    .SYNOPSIS
    Internal: The fingerprint of how Backup-MtTenant reads a type with a delta query, kept with its delta link.

    .DESCRIPTION
    A delta link continues the query that issued it. An incremental run may start from a snapshot's link only when it
    would read the type the same way: the same API version, path, select, expand, filter, delta relationships and
    children, and the same -CloudUsersAndGroupsOnly scope. The fingerprint is the SHA-256 (lowercase hex) of those
    facts as compact JSON, so a catalogue change, such as a property added to select, makes the next run read the type
    in full.

    .EXAMPLE
    Get-MtBackupDeltaFingerprint -Entry (Get-MtBackupCatalogue -Type entra/group) -CloudOnly

    Returns the fingerprint of the groups' delta read with -CloudUsersAndGroupsOnly.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The catalogue entry.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The run reads the type with -CloudUsersAndGroupsOnly.
        [Parameter()]
        [switch] $CloudOnly
    )

    $source = $Entry.source
    $facts = [ordered]@{
        type       = [string]$Entry.type
        apiVersion = [string]$source.apiVersion
        path       = [string]$source.path
        select     = [string[]]@($source.select | Where-Object { $_ })
        expand     = [string[]]@($source.expand | Where-Object { $_ })
        filter     = [string]$source.filter
        delta      = [string[]]@($source.delta.select | Where-Object { $_ })
        children   = @(foreach ($child in @($Entry.children | Where-Object { $_ })) {
                [ordered]@{
                    property   = [string]$child.property
                    path       = [string]$child.path
                    apiVersion = [string]$child.apiVersion
                    select     = [string[]]@($child.select | Where-Object { $_ })
                    ids        = [bool]$child.ids
                    single     = [bool]$child.single
                }
            })
        cloudOnly  = if ($CloudOnly -and $source.cloudOnly) { [ordered]@{ filter = [string]$source.cloudOnly.filter; property = [string]$source.cloudOnly.property } } else { $null }
    }
    $json = ConvertTo-Json -InputObject $facts -Depth 5 -Compress
    $hash = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($json))
    return [System.Convert]::ToHexString($hash).ToLowerInvariant()
}
