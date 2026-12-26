function Test-MtBackupCachedRead {
    <#
    .SYNOPSIS
    Internal: Tells whether the session's Graph cache could answer a backup read of a type with data older than now.

    .DESCRIPTION
    Backup-MtTenant reads through the session cache, as every Maester command does (no read bypasses it). A delta link
    stands for a point in time: the next run gets every change made after it. So a manifest may keep a link only when
    every object stored with it is at least as new as the link. A full read asks for the link before the list, and an
    incremental read reads the changes before it reads the changed objects again, so objects that come from Graph in
    that read are newer than the link. An object that comes from a response cached earlier in the session may be older:
    a change made between that response and the link would be in neither the snapshot nor the next delta read.

    The cache keeps no time, so this answers the question before the type is read: it returns $true when the Graph cache
    or its record of 404 answers already holds a response that a backup read of the type could be answered with. Those
    are the -OutputType Json responses (only backup reads ask for that shape, and a response is cached per shape) of
    the type's collection and of its children's (/groups, /groups/{id}/members: any key under /<apiVersion>/groups).
    Backup-MtTenant then reads the type in full and keeps no delta link, so the next run reads it in full again. The
    responses that checks cache (other shapes) do not count, so Invoke-Maester -Backup keeps its links.

    .EXAMPLE
    Test-MtBackupCachedRead -Entry (Get-MtBackupCatalogue -Type entra/group)

    Returns $true when this session has cached a backup read of groups or their members or owners.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The catalogue entry.
        [Parameter(Mandatory)]
        [object] $Entry
    )

    $source = $Entry.source
    $defaultVersion = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
    $patterns = [System.Collections.Generic.List[string]]::new()
    $reads = @([pscustomobject]@{ path = $source.path; apiVersion = $defaultVersion }) + @($Entry.children | Where-Object { $_ })
    foreach ($read in $reads) {
        $path = ([string]$read.path).Trim('/')
        # The collection: the path up to its first {id}. A registered endpoint can have a base path of its own
        # (https://proxy.example/graph/v1.0/...), so any path segments may come before the version.
        $index = $path.IndexOf('/{')
        if ($index -ge 0) { $path = $path.Substring(0, $index) }
        if ([string]::IsNullOrEmpty($path)) { continue }
        $version = if ($read.apiVersion) { [string]$read.apiVersion } else { $defaultVersion }
        $patterns.Add(('^[a-z][a-z0-9+.-]*://[^/]+(?:/(?:[^/?_]|_(?!\[))+)*?/{0}/{1}(?:[/?(]|_\[|$)' -f @([regex]::Escape($version), [regex]::Escape($path))))
    }
    if ($patterns.Count -eq 0) { return $false }
    $pattern = [regex]::new(($patterns -join '|'), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

    $keys = [System.Collections.Generic.List[string]]::new()
    if ($__MtSession.GraphCache) { foreach ($key in @($__MtSession.GraphCache.Keys)) { $keys.Add([string]$key) } }
    $notFound = Get-MtGraphNotFoundCache
    if ($notFound) { foreach ($key in @($notFound.Keys)) { $keys.Add([string]$key) } }
    foreach ($key in $keys) {
        if ($key.Contains('_[Json]') -and $pattern.IsMatch($key)) { return $true }
    }
    return $false
}
