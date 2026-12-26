function Get-MtBackupTypeCount {
    <#
    .SYNOPSIS
    Internal: Asks Microsoft Graph how many objects a large directory type has, for the progress of Backup-MtTenant.

    .DESCRIPTION
    Only for the large data sets of the directory tier that are a collection of directory objects Graph can count
    with a /$count request and the header ConsistencyLevel: eventual: users, groups, service principals, app
    registrations and devices. The request carries the entry's filter, and with -CloudOnly the filter of
    -CloudUsersAndGroupsOnly (for an entry that leaves out synced objects by a property, the property ne true), so
    the count is of the objects the read returns.

    Any other type gets no request: a config type is small, and the progress of its read shows its objects without a
    total. The count goes through Invoke-MtGraphRequest and its session cache, like every read of the backup.

    Returns the count, or $null when the type is not counted or the request failed: the backup goes on without a total.

    .EXAMPLE
    Get-MtBackupTypeCount -Entry (Get-MtBackupCatalogue -Type 'entra/user')

    Returns the number of users in the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue.
        [Parameter(Mandatory)]
        [object] $Entry,

        # Count only the objects -CloudUsersAndGroupsOnly keeps.
        [Parameter()]
        [switch] $CloudOnly
    )

    $source = $Entry.source
    if ([string]$Entry.tier -ne 'directory' -or [string]$source.kind -ne 'graph' -or $source.singleton -or @($source.keys | Where-Object { $_ }).Count -gt 0) { return $null }
    # The directory object collections that Graph answers /$count for.
    $path = ([string]$source.path).Trim('/')
    if ($path -notin 'users', 'groups', 'servicePrincipals', 'applications', 'devices') { return $null }

    $filters = [System.Collections.Generic.List[string]]::new()
    if ($source.filter) { $filters.Add([string]$source.filter) }
    if ($CloudOnly -and $source.cloudOnly) {
        if ($source.cloudOnly.filter) { $filters.Add([string]$source.cloudOnly.filter) }
        elseif ($source.cloudOnly.property) { $filters.Add("$([string]$source.cloudOnly.property) ne true") }
    }
    $request = @{
        RelativeUri      = "$path/`$count"
        ApiVersion       = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
        ConsistencyLevel = 'eventual'
        OutputType       = 'Json'
    }
    if ($filters.Count -eq 1) { $request.Filter = $filters[0] }
    elseif ($filters.Count -gt 1) { $request.Filter = (@($filters | ForEach-Object { "($_)" }) -join ' and ') }

    try {
        $text = [string](@(Invoke-MtGraphRequest @request) | Select-Object -First 1)
        $count = 0
        if ([int]::TryParse($text.Trim(), [System.Globalization.NumberStyles]::None, [cultureinfo]::InvariantCulture, [ref] $count)) { return $count }
        Write-Verbose "Backup: Graph sent no count for $($Entry.type) ('$text'). It is read without a total."
    } catch {
        Write-Verbose "Backup: $($Entry.type) could not be counted ($($_.Exception.Message)). It is read without a total."
    }
    return $null
}
