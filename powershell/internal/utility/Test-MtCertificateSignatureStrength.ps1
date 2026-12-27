function Test-MtCertificateSignatureStrength {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [object] $Certificate
    )

    $oid = $Certificate.SignatureAlgorithm
    if ($oid -in '1.2.840.113549.1.1.2', '1.2.840.113549.1.1.3', '1.2.840.113549.1.1.4', '1.2.840.113549.1.1.5',
        '1.2.840.10045.4.1', '1.2.840.10040.4.3', '1.3.14.3.2.29') { return $false }
    if ($oid -match '^1\.2\.840\.113549\.1\.1\.(11|12|13|14|15|16)$' -or
        $oid -match '^1\.2\.840\.10045\.4\.3\.[1-4]$' -or
        $oid -match '^2\.16\.840\.1\.101\.3\.4\.3\.([1-9]|1[0-6])$' -or
        $oid -in '1.3.101.112', '1.3.101.113' -or
        (Get-MtPqcAlgorithmClass $oid) -match '^(ML-DSA|SLH-DSA)') { return $true }
    # RSASSA-PSS parameters can select SHA-1: do not approve the PSS OID alone.
    throw "Certificate signature '$oid' requires manual review (including RSASSA-PSS parameters where applicable)."
}
