function Get-MtTlsCertificate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Server,
        [ValidateRange(1, 65535)] [int] $Port = 636,
        [ValidateRange(1, 60)] [int] $MaximumHandshakeSeconds = 10
    )

    if ([uri]::CheckHostName($Server) -ne [UriHostNameType]::Dns -or $Server -match '[\s/:@]') {
        throw 'A TLS certificate probe requires a DNS host name without a scheme, port or credentials.'
    }
    $cacheKey = "TlsCertificate:$($Server.ToLowerInvariant()):$Port"
    if ($__MtSession.PkiCache.ContainsKey($cacheKey)) { return $__MtSession.PkiCache[$cacheKey] }
    $cancel = [Threading.CancellationTokenSource]::new([timespan]::FromSeconds($MaximumHandshakeSeconds))
    $client = [Net.Sockets.TcpClient]::new()
    $stream = $null
    try {
        $client.ConnectAsync($Server, $Port, $cancel.Token).GetAwaiter().GetResult()
        $stream = [Net.Security.SslStream]::new($client.GetStream(), $false)
        $options = [Net.Security.SslClientAuthenticationOptions]::new()
        $options.TargetHost = $Server
        # Platform trust, hostname and validity checks remain enabled. No LDAP bind or client certificate is sent.
        # This inventory does not assess revocation availability or TLS key exchange.
        $stream.AuthenticateAsClientAsync($options, $cancel.Token).GetAwaiter().GetResult()
        if (-not $stream.IsAuthenticated -or -not $stream.RemoteCertificate) { throw 'No authenticated server certificate was returned.' }
        $result = [pscustomobject]@{
            Certificate = ConvertTo-MtCertificateMetadata $stream.RemoteCertificate.GetRawCertData()
            Protocol = $stream.SslProtocol.ToString()
        }
        $__MtSession.PkiCache[$cacheKey] = $result
        return $result
    } finally {
        if ($stream) { $stream.Dispose() }
        $client.Dispose()
        $cancel.Dispose()
    }
}
