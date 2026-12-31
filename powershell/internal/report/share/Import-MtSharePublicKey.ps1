function Import-MtSharePublicKey {
    <#
    .SYNOPSIS
    Makes an ECDiffieHellman object from an uncompressed P-256 point. The caller disposes it.
    #>
    [CmdletBinding()]
    [OutputType([System.Security.Cryptography.ECDiffieHellman])]
    param(
        # 65 bytes: 0x04, X and Y.
        [Parameter(Mandatory)]
        [byte[]] $PublicKey
    )

    if ($PublicKey.Length -ne 65 -or $PublicKey[0] -ne 4) { throw 'Not a P-256 public key.' }
    $point = [System.Security.Cryptography.ECPoint]::new()
    $point.X = [byte[]]$PublicKey[1..32]
    $point.Y = [byte[]]$PublicKey[33..64]
    $parameters = [System.Security.Cryptography.ECParameters]::new()
    $parameters.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256
    $parameters.Q = $point
    [System.Security.Cryptography.ECDiffieHellman]::Create($parameters)
}
