function Get-MtDirectoryObjects {
    <#
    .SYNOPSIS
        Get directory objects by their object id's.
    .DESCRIPTION
        This function retrieves directory objects from Microsoft Graph by their object id's.
        Each object is read with a GET on "directoryObjects/{id}" through Invoke-MtGraphRequest, which batches the
        requests and caches each answer for the session. (The "directoryObjects/getByIds" POST is not cached.)
        The function takes an array of object id's as input and returns the corresponding directory objects.
        Objects that no longer exist are left out, except with -AsMarkdown, which lists them by id.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'This command updates multiple tests')]
    [CmdletBinding()]
    [OutputType([string], [object[]])]
    param(
        # The object id's of the directory objects to retrieve.
        [Parameter(Mandatory = $true)]
        [string[]] $ObjectId,

        # If true, returns the objects as markdown.
        [switch] $AsMarkdown = $false
    )

    $values = @(
        try {
            Invoke-MtGraphRequest -RelativeUri 'directoryObjects' -UniqueId @($ObjectId | Select-Object -Unique) -Select 'id', 'displayName' -ApiVersion beta -ErrorAction Stop
        } catch {
            # A batch leaves a missing object out, but a single request for it throws.
            if (-not (Test-MtGraphNotFoundError $_)) { throw }
        }
    )
    if ($AsMarkdown) {
        $markdown = if ($values) { Get-GraphObjectMarkdown -GraphObjects $values }
        # A deleted object can still hold a role assignment, so list it by id rather than hide it.
        $missing = $ObjectId | Select-Object -Unique | Where-Object { $_ -notin $values.id } |
            ForEach-Object { "  - $_ (not found in Entra ID, probably deleted)`n" }
        return "$markdown$(-join $missing)"
    }
    return $values
}
