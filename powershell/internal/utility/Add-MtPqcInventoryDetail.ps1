function Add-MtPqcInventoryDetail {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Certificates,
        [int] $RecommendedRsaKeyBits = 3072,
        [int] $RecommendedEcKeyBits = 256
    )

    if ($Certificates.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -SkippedCustomReason 'No certificates were returned by the completed inventory.'
    }
    $advisoryCount = 0
    $table = "| Object | Thumbprint | Public key OID / class | Signature OID / class | Expires (UTC) | Planning advisory |`n| --- | --- | --- | --- | --- | --- |`n"
    foreach ($item in $Certificates) {
        $cert = $item.Certificate
        $name = Get-MtSafeMarkdown -Text ([string]$item.Name)
        $keyClass = Get-MtPqcAlgorithmClass $cert.PublicKeyOid
        $signatureClass = Get-MtPqcAlgorithmClass $cert.SignatureAlgorithm
        $advisory = 'Meets configured key-size target; PQC migration still requires separate planning.'
        if ($cert.Algorithm -eq 'RSA' -and $cert.KeySize -lt $RecommendedRsaKeyBits) {
            $advisory = "Plan replacement: RSA $($cert.KeySize) bits is below the configured $RecommendedRsaKeyBits-bit target."
            $advisoryCount++
        } elseif ($cert.Algorithm -eq 'ECDSA' -and $cert.KeySize -lt $RecommendedEcKeyBits) {
            $advisory = "Plan replacement: EC $($cert.KeySize) bits is below the configured $RecommendedEcKeyBits-bit target."
            $advisoryCount++
        } elseif ($keyClass -like 'Unclassified*' -or $signatureClass -like 'Unclassified*') {
            $advisory = 'Review an unclassified algorithm; no readiness judgement was made.'
            $advisoryCount++
        }
        $table += "| $name | $($cert.Thumbprint) | $($cert.PublicKeyOid) / $keyClass | $($cert.SignatureAlgorithm) / $signatureClass | $($cert.NotAfter.ToString('u')) | $advisory |`n"
    }
    $message = "The certificate cryptographic inventory was collected. This is informational: a classical algorithm is not a failed control. Key-size targets are organizational migration goals, not a declaration that RSA 2048 or EC 256 is universally insecure. A PQ signature OID does not establish end-to-end PQC readiness. TLS key exchange, certificate-chain validation, HSM support and application interoperability are not assessed by this inventory."
    if ($advisoryCount -gt 0) {
        Add-MtTestResultDetail -Investigate -Result "$advisoryCount planning advisory item(s). $message`n`n$table"
    } else {
        Add-MtTestResultDetail -Result "Well done. $message`n`n$table"
    }
    return $true
}
