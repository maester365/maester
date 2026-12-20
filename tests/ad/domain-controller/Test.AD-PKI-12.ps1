function Test-MtAdDcCertificateKeyPlanning {
    <#
    .SYNOPSIS
    Reports the public-key strength of certificates actually offered by domain controller LDAPS listeners.
    .DESCRIPTION
    Inventories every DC discovered in the connected forest configuration and probes TCP 636 with normal TLS
    certificate validation. Keys below organizational targets and unmeasured DCs produce Info advisories.
    #>
    [MaesterTest(
        Id = 'AD-PKI-12',
        Title = 'Domain controller LDAPS certificate keys should meet the configured migration target.',
        Product = 'ad',
        Feature = 'domain-controllers',
        Area = 'infrastructure',
        ResourceType = 'DomainController',
        Severity = 'Info',
        Mitre = 'None',
        Control = 'nist-800-53-r5:CM-8',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:nTDSDSA:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Allow one verified TLS connection per discovered domain controller on TCP 636.
        [bool] $EnableLdapsInventory = $false,
        # Organizational RSA key-size target, in bits, for informational migration advisories.
        [ValidateRange(2048, 16384)]
        [int] $RecommendedRsaKeyBits = 3072,
        # Organizational elliptic-curve key-size target, in bits, for informational migration advisories.
        [ValidateRange(256, 521)]
        [int] $RecommendedEcKeyBits = 256,
        # Maximum total time, in seconds, for one DC TCP connection and TLS handshake.
        [ValidateRange(1, 60)]
        [int] $MaximumHandshakeSeconds = 10
    )

    if (-not $EnableLdapsInventory) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set EnableLdapsInventory to true to inventory domain controller LDAPS certificates.'
    }

    $records = @(Get-MtAdDcTlsCertificate -MaximumHandshakeSeconds $MaximumHandshakeSeconds)
    $rows = @(foreach ($record in $records) {
        $meetsTarget = $false
        if ($record.MeasurementError) {
            $observed = "Not measured: $($record.MeasurementError)"
        } else {
            $cert = $record.Certificate
            $observed = "$($record.Protocol); $($cert.Algorithm) / $($cert.KeySize) bits; OID=$($cert.PublicKeyOid); thumbprint=$($cert.Thumbprint); expires=$($cert.NotAfter.ToString('u'))"
            try {
                $meetsTarget = Test-MtCertificateKeyStrength -Certificate $cert -MinimumRsaKeyBits $RecommendedRsaKeyBits -MinimumEcKeyBits $RecommendedEcKeyBits
            } catch {
                $observed += "; Manual review: $($_.Exception.Message)"
            }
        }
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Measured LDAPS certificate: RSA >= $RecommendedRsaKeyBits bits; EC >= $RecommendedEcKeyBits bits; recognized modern alternatives"
            Compliant = $meetsTarget; Status = if ($meetsTarget) { 'Passed' } else { 'Investigate' }
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Review the keys actually offered on DC LDAPS port 636. Configured key-size targets are migration goals; RSA 2048 is not declared universally insecure. Unmeasured DCs require investigation. This Info inventory is not scored and does not assess PKINIT certificates.'
}
