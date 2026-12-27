function Test-MtCertificateKeyStrength {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [object] $Certificate,
        [int] $MinimumRsaKeyBits = 2048,
        [int] $MinimumEcKeyBits = 256
    )

    switch ($Certificate.Algorithm) {
        'RSA' { return $Certificate.KeySize -ge $MinimumRsaKeyBits }
        'ECDSA' { return $Certificate.KeySize -ge $MinimumEcKeyBits }
    }
    if ($Certificate.PublicKeyOid -in '1.3.101.112', '1.3.101.113') { return $true }
    if ((Get-MtPqcAlgorithmClass $Certificate.PublicKeyOid) -match '^(ML-DSA|SLH-DSA)') { return $true }
    throw "Unsupported certificate public-key algorithm '$($Certificate.PublicKeyOid)'; review its strength manually."
}
