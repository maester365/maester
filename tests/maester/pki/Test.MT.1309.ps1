function Test-MtPqcCertificateInventory {
    <#
    .SYNOPSIS
    Collects an informational public-certificate inventory for PQC migration planning.
    #>
    [MaesterTest(
        Id = 'MT.1309',
        Title = 'Certificate algorithms should be inventoried for PQC migration planning.',
        Product = 'pki',
        Feature = 'certificate-inventory',
        Area = 'infrastructure',
        ResourceType = 'Certificate',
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
        # Paths to DER or PEM public certificates to inventory; no private keys are required.
        [string[]] $CertificatePaths,
        # Organizational RSA key-size target, in bits, for informational migration advisories.
        [ValidateRange(2048, 16384)]
        [int] $RecommendedRsaKeyBits = 3072,
        # Organizational elliptic-curve key-size target, in bits, for informational migration advisories.
        [ValidateRange(256, 521)]
        [int] $RecommendedEcKeyBits = 256
    )

    if (-not $CertificatePaths) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set CertificatePaths in TestSettings.Parameters to the public DER or PEM certificate files to inventory.'
    }
    $certificates = @(foreach ($path in $CertificatePaths) {
        $file = (Resolve-Path -LiteralPath $path -ErrorAction Stop).Path
        $bytes = [IO.File]::ReadAllBytes($file)
        $text = [Text.Encoding]::UTF8.GetString($bytes)
        if ($text -match '-----BEGIN CERTIFICATE-----') {
            $pemMatches = [regex]::Matches($text, '-----BEGIN CERTIFICATE-----\s*(?<Der>[A-Za-z0-9+/=\s]+?)\s*-----END CERTIFICATE-----')
            $blockCount = [regex]::Matches($text, '-----BEGIN CERTIFICATE-----').Count
            if ($pemMatches.Count -eq 0 -or $pemMatches.Count -ne $blockCount) { throw 'The PEM file contains an invalid public certificate block; the inventory is incomplete.' }
            foreach ($match in $pemMatches) {
                [pscustomobject]@{ Name = [IO.Path]::GetFileName($file); Certificate = ConvertTo-MtCertificateMetadata $match.Groups['Der'].Value }
            }
        } else {
            [pscustomobject]@{ Name = [IO.Path]::GetFileName($file); Certificate = ConvertTo-MtCertificateMetadata $bytes }
        }
    })
    return Add-MtPqcInventoryDetail -Certificates $certificates -RecommendedRsaKeyBits $RecommendedRsaKeyBits -RecommendedEcKeyBits $RecommendedEcKeyBits
}
