function Test-MtCertificatePublication {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Publication,
        [Parameter(Mandatory)] [string] $TemporaryDirectory,
        [string] $OpenSslPath = 'openssl',
        [int] $MaximumRequestSeconds = 10,
        [int] $MaximumResponseBytes = 1048576,
        [switch] $UseActiveDirectory
    )

    $uri = [uri]$Publication.Uri
    $delivery = 'HTTP 200'
    if ($uri.Scheme -notin 'http', 'https' -and -not ($UseActiveDirectory -and $uri.Scheme -in 'ldap', 'ldaps')) {
        return [pscustomobject]@{ Status = 'Investigate'; Detail = "Scheme '$($uri.Scheme)' is not measured by this publication probe." }
    }
    try {
        $bytes = if ($uri.Scheme -in 'ldap', 'ldaps') {
            $delivery = 'Authenticated LDAP'
            Get-MtAdPkiPublicationContent -Publication $Publication -MaximumRequestSeconds $MaximumRequestSeconds
        } else {
            Get-MtPkiHttpContent -Uri $uri -MaximumSeconds $MaximumRequestSeconds -MaximumBytes $MaximumResponseBytes
        }
        if (@($bytes).Count -gt $MaximumResponseBytes) { throw 'Publication data exceeds MaximumResponseBytes.' }
    } catch [NotSupportedException] {
        return [pscustomobject]@{ Status = 'Investigate'; Detail = $_.Exception.Message }
    } catch {
        return [pscustomobject]@{ Status = 'Failed'; Detail = $_.Exception.Message }
    }
    $target = Join-Path $TemporaryDirectory ([guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllBytes($target, $bytes)
    $format = if ([Text.Encoding]::ASCII.GetString($bytes) -match '-----BEGIN') { 'PEM' } else { 'DER' }
    $issuer = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('x509', '-in', $Publication.CertificatePath, '-inform', $Publication.Format, '-noout', '-issuer', '-nameopt', 'RFC2253')
    $expectedIssuer = ($issuer.Output.Trim() -replace '^issuer=', '')
    if ($Publication.Kind -eq 'Aia') {
        $result = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('x509', '-in', $target, '-inform', $format, '-noout', '-subject', '-nameopt', 'RFC2253', '-checkend', '0')
        $subject = [regex]::Match($result.Output, '(?m)^subject=(.+)$').Groups[1].Value.Trim()
        $valid = $result.ExitCode -eq 0 -and $subject -eq $expectedIssuer
        return [pscustomobject]@{ Status = $(if ($valid) { 'Passed' } else { 'Failed' }); Detail = $(if ($valid) { "$delivery; parseable, unexpired issuer certificate with matching subject. Signature path not assessed." } else { "$delivery did not contain an unexpired issuer certificate with the expected subject (DER/PEM required)." }) }
    }
    $result = Invoke-MtOpenSsl -OpenSslPath $OpenSslPath -ArgumentList @('crl', '-in', $target, '-inform', $format, '-noout', '-issuer', '-lastupdate', '-nextupdate', '-nameopt', 'RFC2253')
    if ($result.ExitCode -ne 0) { return [pscustomobject]@{ Status = 'Failed'; Detail = "$delivery body is not a DER/PEM CRL." } }
    $crlIssuer = [regex]::Match($result.Output, '(?m)^issuer=(.+)$').Groups[1].Value.Trim()
    $last = [regex]::Match($result.Output, '(?m)^lastUpdate=(.+)$').Groups[1].Value.Trim()
    $next = [regex]::Match($result.Output, '(?m)^nextUpdate=(.+)$').Groups[1].Value.Trim()
    $style = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    $lastDate = [DateTimeOffset]::MinValue
    $nextDate = [DateTimeOffset]::MinValue
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $dates = [DateTimeOffset]::TryParseExact(($last -replace '\s+', ' '), "MMM d HH:mm:ss yyyy 'GMT'", $culture, $style, [ref]$lastDate) -and [DateTimeOffset]::TryParseExact(($next -replace '\s+', ' '), "MMM d HH:mm:ss yyyy 'GMT'", $culture, $style, [ref]$nextDate)
    $now = [DateTimeOffset]::UtcNow
    $valid = $dates -and $lastDate -le $now -and $nextDate -gt $now -and $crlIssuer -eq $expectedIssuer
    [pscustomobject]@{ Status = $(if ($valid) { 'Passed' } else { 'Failed' }); Detail = "$delivery; CRL issuer matches=$($crlIssuer -eq $expectedIssuer); thisUpdate=$last; nextUpdate=$next. CRL signature and delta/base pairing are not assessed." }
}
