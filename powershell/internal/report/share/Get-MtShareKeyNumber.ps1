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

    # Maester Pro hashes the same text, so changing it changes every number.
    [byte[]] $data = [System.Text.Encoding]::ASCII.GetBytes('maester-desktop share safety v1 ') + $PublicKey
    [byte[]] $start = [System.Security.Cryptography.SHA256]::HashData($data)[0..7]
    [array]::Reverse($start)
    $value = [System.BitConverter]::ToUInt64($start, 0) % [uint64]1000000000000
    $digits = $value.ToString('D12', [cultureinfo]::InvariantCulture)
    '{0} {1} {2}' -f $digits.Substring(0, 4), $digits.Substring(4, 4), $digits.Substring(8, 4)
}
