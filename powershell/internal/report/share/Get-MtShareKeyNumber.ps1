function Get-MtShareKeyNumber {
    <#
    .SYNOPSIS
    Gets the twelve digits that two people compare to check a share's public key, as Maester Pro shows them.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The public key as an uncompressed P-256 point.
        [Parameter(Mandatory)]
        [byte[]] $PublicKey
    )

    # Slow on purpose: twelve digits are few enough to search for another key with the same number, unless each try costs
    # a million hashes. Maester Pro works the number out in the same way, so changing it here means changing it there.
    [byte[]] $salt = [System.Text.Encoding]::ASCII.GetBytes('maester-desktop share safety v2')
    [byte[]] $start = [System.Security.Cryptography.Rfc2898DeriveBytes]::Pbkdf2($PublicKey, $salt, 1000000, [System.Security.Cryptography.HashAlgorithmName]::SHA256, 8)
    [array]::Reverse($start)
    $value = [System.BitConverter]::ToUInt64($start, 0) % [uint64]1000000000000
    $digits = $value.ToString('D12', [cultureinfo]::InvariantCulture)
    '{0} {1} {2}' -f $digits.Substring(0, 4), $digits.Substring(4, 4), $digits.Substring(8, 4)
}
