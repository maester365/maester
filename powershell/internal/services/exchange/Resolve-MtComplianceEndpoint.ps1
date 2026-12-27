function Resolve-MtComplianceEndpoint {
    <#
    .SYNOPSIS
    Finds the regional Security & Compliance host of the tenant once per connection.

    .DESCRIPTION
    Sends the first request to the global host without following redirects. A redirect names the tenant's
    regional host; ConvertTo-MtRegionalEndpoint turns it into an https address on port 443 under the global
    host, and the connection keeps it for every later request. Any other answer means the global host serves
    the tenant. PowerShell would otherwise follow the redirect to the port the service names (446 or another),
    which some networks block, and drop the token on the way.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        # The connection kept by Set-MtServiceToken.
        [Parameter(Mandatory)]
        [object] $Connection,

        [Parameter(Mandatory)]
        [hashtable] $Headers,

        [Parameter(Mandatory)]
        [string] $Body
    )

    $baseUri = [uri]$Connection.BaseUri
    $uri = '{0}/adminapi/beta/{1}/InvokeCommand' -f $baseUri.GetLeftPart([System.UriPartial]::Authority), [uri]::EscapeDataString($Connection.TenantId)

    $handler = [System.Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [System.Net.Http.HttpClient]::new($handler)
    # As long as the transport's own request: the first request is a real read, and some take minutes.
    $client.Timeout = [timespan]::FromSeconds(600)
    $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, $uri)
    foreach ($name in $Headers.Keys) {
        if ($name -ne 'Accept') { $null = $request.Headers.TryAddWithoutValidation($name, [string]$Headers[$name]) }
    }
    $null = $request.Headers.TryAddWithoutValidation('Accept', [string]$Headers['Accept'])
    $request.Content = [System.Net.Http.StringContent]::new($Body, [System.Text.Encoding]::UTF8, 'application/json')
    try {
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
    } catch {
        $client.Dispose()
        throw "Maester could not reach Security & Compliance at $($baseUri.Host): $($_.Exception.GetBaseException().Message)"
    } finally {
        $request.Dispose()
    }
    try {
        $status = [int]$response.StatusCode
        if ($status -in 301, 302, 303, 307, 308 -and $response.Headers.Location) {
            $regional = ConvertTo-MtRegionalEndpoint -BaseUri $baseUri -Location $response.Headers.Location
            if (-not $regional) {
                throw "Security & Compliance redirected Maester to $($response.Headers.Location.Host), which is not a regional host Maester knows."
            }
            Write-Verbose "Security & Compliance: the tenant is served by $regional."
            $Connection.BaseUri = $regional
            $Connection.ResolveRegion = $false
        } elseif ($status -ge 200 -and $status -lt 300) {
            # The global host serves the tenant.
            $Connection.ResolveRegion = $false
        }
        # Any other answer (throttling, a server or token error) decides nothing: the lookup runs again next time.
    } finally {
        $response.Dispose()
        $client.Dispose()
    }
}
