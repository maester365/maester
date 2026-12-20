function Test-MtPqcTlsInventory {
    <#
    .SYNOPSIS
    Records the group and signature observed in a verified TLS 1.3 handshake.
    #>
    [MaesterTest(
        Id = 'MT.1308',
        Title = 'TLS endpoints should have measured PQC migration information.',
        Product = 'pki',
        Feature = 'tls',
        Area = 'infrastructure',
        ResourceType = 'Endpoint',
        Severity = 'Info',
        Mitre = 'None',
        Control = 'nist-800-53-r5:CM-8',
        Service = 'None',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Explicit HTTPS origins to probe; each receives one verified TLS 1.3 handshake.
        [string[]] $Endpoints,
        # Path or application name of OpenSSL 3.5 or later with hybrid ML-KEM groups.
        [string] $OpenSslPath = 'openssl',
        # Optional PEM CA bundle for private test or enterprise certificate authorities.
        [string] $TrustedCaFile,
        # Maximum time, in seconds, allowed for one endpoint handshake.
        [ValidateRange(1, 60)]
        [int] $MaximumHandshakeSeconds = 10
    )

    if (-not $Endpoints) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set Endpoints in TestSettings.Parameters to the HTTPS origins to probe.'
    }
    $rows = @(foreach ($endpoint in ($Endpoints | Select-Object -Unique)) {
        Get-MtTlsHandshake -Endpoint $endpoint -OpenSslPath $OpenSslPath -TrustedCaFile $TrustedCaFile -MaximumHandshakeSeconds $MaximumHandshakeSeconds
    })
    $table = "| Endpoint | Verified protocol | Negotiated group | Hybrid ML-KEM observed | Handshake signature |`n| --- | --- | --- | --- | --- |`n"
    foreach ($row in $rows) {
        $origin = Get-MtSafeMarkdown -Text ($row.Endpoint)
        $signature = Get-MtSafeMarkdown -Text ($row.HandshakeSignature)
        $table += "| $origin | $($row.Protocol) | $($row.Group) | $($row.HybridKeyExchange) | $signature |`n"
    }
    Add-MtTestResultDetail -Result "Well done. Verified TLS 1.3 handshake observations were collected. This informational result does not score classical cryptography as a failure. A negotiated hybrid group proves that handshake only; it does not establish PQ certificate-chain signatures, HSM readiness or application-wide compatibility. An unmeasured TLS 1.2-only, unreachable or untrusted endpoint is an error, never a readiness conclusion.`n`n$table"
    return $true
}
