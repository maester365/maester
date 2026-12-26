function Get-MtCertificatePublicationUri {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $CertificatePath,
        [string] $OpenSslPath = 'openssl'
    )

    $file = (Resolve-Path -LiteralPath $CertificatePath -ErrorAction Stop).Path
    $format = if ([IO.File]::ReadAllText($file) -match '-----BEGIN CERTIFICATE-----') { 'PEM' } else { 'DER' }
    $result = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('x509', '-in', $file, '-inform', $format, '-noout', '-ext', 'authorityInfoAccess,crlDistributionPoints,freshestCRL')
    if ($result.ExitCode -ne 0) { throw "Cannot read certificate publication extensions in '$([IO.Path]::GetFileName($file))'." }
    $kind = ''
    foreach ($line in ($result.Output -split '\r?\n')) {
        if ($line -match 'CRL Distribution Points:') { $kind = 'Cdp' }
        if ($line -match 'Freshest CRL:') { $kind = 'DeltaCrl' }
        if ($line -match 'Authority Information Access:') { $kind = 'Aia' }
        if ($line -match '^\s*CA Issuers - URI:(.+)$') {
            [pscustomobject]@{ Kind = 'Aia'; Uri = $Matches[1].Trim(); CertificatePath = $file; Format = $format }
        } elseif ($line -match '^\s*OCSP - URI:(.+)$') {
            [pscustomobject]@{ Kind = 'Ocsp'; Uri = $Matches[1].Trim(); CertificatePath = $file; Format = $format }
        } elseif ($kind -in 'Cdp', 'DeltaCrl' -and $line -match '^\s*URI:(.+)$') {
            [pscustomobject]@{ Kind = $kind; Uri = $Matches[1].Trim(); CertificatePath = $file; Format = $format }
        }
    }
}
