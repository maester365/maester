function Test-MtPkiPublicationEndpoint {
    <#
    .SYNOPSIS
    Checks HTTP(S) AIA and CRL publication endpoints embedded in public certificates.
    #>
    [MaesterTest(
        Id = 'MT.1310',
        Title = 'Certificate AIA and CRL publication endpoints should return usable content.',
        Product = 'pki',
        Feature = 'revocation-publication',
        Area = 'infrastructure',
        ResourceType = 'Endpoint',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1649',
        Control = 'nist-800-53-r5:SC-17',
        Service = 'None',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Public DER/PEM certificate files whose embedded publication URLs are authorized to be probed.
        [string[]] $CertificatePaths,
        # OpenSSL application used to parse certificate and CRL content.
        [string] $OpenSslPath = 'openssl',
        # Maximum time, in seconds, for one HTTP(S) publication request.
        [ValidateRange(1, 60)]
        [int] $MaximumRequestSeconds = 10,
        # Maximum bytes accepted from one publication endpoint.
        [ValidateRange(1024, 10485760)]
        [int] $MaximumResponseBytes = 1048576
    )

    if (-not $CertificatePaths) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set CertificatePaths to public certificates. Their embedded AIA/CDP URLs define the authorized probe targets.'
    }
    $temporary = Join-Path ([IO.Path]::GetTempPath()) ('maester-pki-publication-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $temporary -ItemType Directory
    try {
        $publications = @(foreach ($path in $CertificatePaths) { Get-MtCertificatePublicationUri -CertificatePath $path -OpenSslPath $OpenSslPath | Where-Object Kind -NE Ocsp })
        $rows = @(foreach ($publication in $publications) {
            $result = Test-MtCertificatePublication -Publication $publication -TemporaryDirectory $temporary -OpenSslPath $OpenSslPath -MaximumRequestSeconds $MaximumRequestSeconds -MaximumResponseBytes $MaximumResponseBytes
            $uri = [uri]$publication.Uri
            $safeUri = $uri.GetComponents([UriComponents]::SchemeAndServer -bor [UriComponents]::PathAndQuery, [UriFormat]::UriEscaped)
            [pscustomobject]@{ Name = "$([IO.Path]::GetFileName($publication.CertificatePath)) / $($publication.Kind)"; Id = $safeUri; Observed = $result.Detail; Expected = 'Usable issuer certificate or current CRL'; Compliant = ($result.Status -eq 'Passed'); Status = $result.Status }
        })
        return Add-MtPkiResultDetail -Rows $rows -Summary 'Every embedded HTTP(S) AIA/CDP target should return the expected public PKI object. LDAP and other unmeasured schemes prevent a passed readiness conclusion.'
    } finally { Remove-Item -LiteralPath $temporary -Recurse -Force }
}
