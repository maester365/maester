function Test-MtPkiOcspResponder {
    <#
    .SYNOPSIS
    Sends actual OCSP requests and verifies signed responder results for configured public certificates.
    #>
    [MaesterTest(
        Id = 'MT.1311',
        Title = 'OCSP endpoints should return a verified status for the issued certificate.',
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
        # Public DER/PEM leaf certificates whose embedded OCSP URLs are authorized to be queried.
        [string[]] $CertificatePaths,
        # PEM files containing the issuers of the leaf certificates; matching is by distinguished name.
        [string[]] $IssuerCertificatePaths,
        # PEM trust bundle used to verify responder signatures; no verification bypass is used.
        [string] $TrustedCaFile,
        # OpenSSL application used for real OCSP requests and response verification.
        [string] $OpenSslPath = 'openssl',
        # Maximum time, in seconds, for one responder request.
        [ValidateRange(1, 60)]
        [int] $MaximumRequestSeconds = 10,
        # Maximum age, in hours, for a response without an explicit nextUpdate.
        [ValidateRange(1, 720)]
        [int] $MaximumResponseAgeHours = 24
    )

    if (-not $CertificatePaths -or -not $IssuerCertificatePaths -or -not $TrustedCaFile) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set CertificatePaths, IssuerCertificatePaths and TrustedCaFile for the OCSP probe. Use public certificate files only.'
    }
    $trust = (Resolve-Path -LiteralPath $TrustedCaFile -ErrorAction Stop).Path
    $issuers = @(foreach ($path in $IssuerCertificatePaths) {
        $file = (Resolve-Path -LiteralPath $path -ErrorAction Stop).Path
        $read = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('x509', '-in', $file, '-noout', '-subject', '-nameopt', 'RFC2253')
        if ($read.ExitCode -ne 0) { throw 'An issuer file is not a PEM certificate.' }
        [pscustomobject]@{ Path = $file; Subject = ($read.Output.Trim() -replace '^subject=', '') }
    })
    $rows = @(foreach ($path in $CertificatePaths) {
        $publications = @(Get-MtCertificatePublicationUri -CertificatePath $path -OpenSslPath $OpenSslPath | Where-Object Kind -EQ Ocsp)
        foreach ($publication in $publications) {
            $uri = [uri]$publication.Uri
            if ($uri.Scheme -notin 'http', 'https' -or $uri.UserInfo -or $uri.Fragment) { throw 'OCSP URLs must be HTTP(S) without embedded credentials or fragments.' }
            $read = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('x509', '-in', $publication.CertificatePath, '-inform', $publication.Format, '-noout', '-issuer', '-nameopt', 'RFC2253')
            $expectedIssuer = ($read.Output.Trim() -replace '^issuer=', '')
            $matching = @($issuers | Where-Object Subject -EQ $expectedIssuer)
            if ($matching.Count -ne 1) { throw "Exactly one configured issuer must match the certificate '$([IO.Path]::GetFileName($path))'." }
            $result = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -MaximumSeconds $MaximumRequestSeconds -ArgumentList @('ocsp', '-issuer', $matching[0].Path, '-cert', $publication.CertificatePath, '-url', $uri.AbsoluteUri, '-CAfile', $trust, '-no_nonce', '-timeout', [string]$MaximumRequestSeconds, '-status_age', [string]($MaximumResponseAgeHours * 3600))
            $verified = $result.ExitCode -eq 0 -and $result.Error -match 'Response verify OK' -and $result.Output -match ': (good|revoked)(?:\r?\n|$)'
            $status = if ($result.Output -match ': (good|revoked|unknown)(?:\r?\n|$)') { $Matches[1] } else { 'No verified certificate status' }
            [pscustomobject]@{
                Name = [IO.Path]::GetFileName($path); Id = $uri.AbsoluteUri
                Observed = "OCSP status=$status; response signature and freshness verified=$verified"
                Expected = 'A signed, current good or revoked response for the requested certificate'; Compliant = $verified
            }
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'OCSP must return a verified status for the requested certificate. A signed revoked status proves responder operation; this endpoint-health check does not certify that the leaf certificate is usable.'
}
