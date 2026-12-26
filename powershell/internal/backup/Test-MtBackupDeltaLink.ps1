function Test-MtBackupDeltaLink {
    <#
    .SYNOPSIS
    Internal: Checks a delta link kept in a backup manifest before Backup-MtTenant reads it, and returns the request it stands for.

    .DESCRIPTION
    An incremental run reads the changes since the last snapshot from the @odata.deltaLink that snapshot's manifest
    keeps. The manifest is a file in the backup folder, so its text is data, not a trusted URL: a link is used only when
    it is the delta query of the entry on the connected Graph endpoint, with nothing but a state token in its query:

    - an absolute https URI on the endpoint's host and default port, with no user info and no fragment;
    - its path is /<apiVersion><path>/delta (the entry's own, compared without case);
    - its query is one $deltatoken with a value, and nothing else.

    Returns RelativeUri (<path>/delta, without the leading /) and QueryParameters (@{ '$deltatoken' = <token> }),
    which Invoke-MtGraphRequest sends to the connected endpoint, so the request never goes anywhere the link names. Any
    other link returns $null and the run reads the type in full.

    .EXAMPLE
    Test-MtBackupDeltaLink -DeltaLink $record.delta.link -ApiVersion v1.0 -Path /groups -GraphEndpoint https://graph.microsoft.com

    Returns the request for the link, or $null when it is not the groups delta query on graph.microsoft.com.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The delta link, as the manifest holds it.
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $DeltaLink,

        # The entry's API version (v1.0 or beta).
        [Parameter(Mandatory)]
        [string] $ApiVersion,

        # The entry's path, such as /groups.
        [Parameter(Mandatory)]
        [string] $Path,

        # The connected Graph endpoint, such as https://graph.microsoft.com (Get-MgEnvironment's GraphEndpoint for the
        # connection's environment).
        [Parameter(Mandatory)]
        [string] $GraphEndpoint
    )

    if ([string]::IsNullOrWhiteSpace($DeltaLink) -or $DeltaLink.Length -gt 16384) { return $null }
    $link = $null
    if (-not [uri]::TryCreate($DeltaLink, [System.UriKind]::Absolute, [ref] $link)) { return $null }
    $endpoint = $null
    if (-not [uri]::TryCreate($GraphEndpoint, [System.UriKind]::Absolute, [ref] $endpoint)) { return $null }

    if ($link.Scheme -ne 'https' -or $endpoint.Scheme -ne 'https') { return $null }
    if (-not [string]::Equals($link.Host, $endpoint.Host, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
    if (-not $link.IsDefaultPort -or $link.UserInfo -or $link.Fragment) { return $null }

    $expectedPath = '/{0}/{1}/delta' -f $ApiVersion, $Path.Trim('/')
    if (-not [string]::Equals($link.AbsolutePath, $expectedPath, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }

    # Exactly one parameter, $deltatoken, split at its first = (a token may hold = of its own).
    $query = $link.Query.TrimStart('?')
    if ([string]::IsNullOrEmpty($query) -or $query.Contains('&')) { return $null }
    $separator = $query.IndexOf('=')
    if ($separator -lt 1) { return $null }
    $name = [System.Net.WebUtility]::UrlDecode($query.Substring(0, $separator))
    $token = [System.Net.WebUtility]::UrlDecode($query.Substring($separator + 1))
    if ($name -ne '$deltatoken' -or [string]::IsNullOrWhiteSpace($token)) { return $null }
    # A state token is opaque text from Graph; control characters or spaces in it mean it is not one.
    if ($token -match '[\s\p{C}]') { return $null }

    return @{
        RelativeUri     = '{0}/delta' -f $Path.Trim('/')
        QueryParameters = @{ '$deltatoken' = $token }
    }
}
