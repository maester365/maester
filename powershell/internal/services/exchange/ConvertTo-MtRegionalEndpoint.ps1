function ConvertTo-MtRegionalEndpoint {
    <#
    .SYNOPSIS
    Turns the redirect the global Security & Compliance host sends into the address of the tenant's regional host.

    .DESCRIPTION
    The global Security & Compliance host answers a tenant outside its own forest with a redirect to a regional
    host, such as aus01b.ps.compliance.protection.outlook.com, often on a port other than 443. The
    ExchangeOnlineManagement module keeps only the first label of that host and puts it in front of the global host,
    on the standard https port. This does the same, so the token only ever goes to a subdomain of the host the
    connection names, on port 443.

    Returns the regional base address, or nothing when the redirect names no usable label.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The connection's base address, such as https://ps.compliance.protection.outlook.com.
        [Parameter(Mandatory)]
        [uri] $BaseUri,

        # The Location of the redirect.
        [Parameter(Mandatory)]
        [uri] $Location
    )

    if (-not $Location.IsAbsoluteUri -or [string]::IsNullOrEmpty($Location.Host)) { return }
    $label = $Location.Host.Split('.')[0]
    if ($label -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$') { return }
    # Already regional: the redirect pointed back at the host we asked.
    if ($BaseUri.Host.StartsWith("$label.", [System.StringComparison]::OrdinalIgnoreCase)) { return }
    return 'https://{0}.{1}' -f $label.ToLowerInvariant(), $BaseUri.Host
}
