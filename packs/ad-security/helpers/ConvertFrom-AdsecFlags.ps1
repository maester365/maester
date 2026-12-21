function ConvertFrom-AdsecFlagValue {
    <#
    .SYNOPSIS
    Names the bits set in a flag value, from an ordered table of name to bit. Bits the table does not name
    are returned as hexadecimal, so nothing set is ever hidden.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [long] $Value,

        [Parameter(Mandatory)]
        [System.Collections.Specialized.OrderedDictionary] $Table
    )

    # A 32-bit flag value read as a negative signed integer (0x80000000 and up) is the same bits.
    if ($Value -lt 0 -and $Value -ge [int]::MinValue) { $Value = $Value -band 4294967295L }
    $known = 0L
    foreach ($name in $Table.Keys) {
        $bit = [long]$Table[$name]
        $known = $known -bor $bit
        if ($Value -band $bit) { $name }
    }
    $unknown = $Value -band (-bnot $known)
    if ($unknown) { '0x{0:X}' -f $unknown }
}

function ConvertFrom-AdsecEncryptionType {
    <#
    .SYNOPSIS
    Names the Kerberos encryption types and features set in msDS-SupportedEncryptionTypes.

    .DESCRIPTION
    Bit values are from MS-KILE 2.2.7 (Supported Encryption Types Bit Flags). An empty or zero value means
    the account has no explicit setting, and the domain controller's defaults apply.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object] $Value
    )

    process {
        if ($null -eq $Value -or [string]$Value -eq '' -or [long]$Value -eq 0) { return 'NotSet' }
        $table = [ordered]@{
            'DES-CBC-CRC'                = 0x1
            'DES-CBC-MD5'                = 0x2
            'RC4-HMAC'                   = 0x4
            'AES128-CTS-HMAC-SHA1-96'    = 0x8
            'AES256-CTS-HMAC-SHA1-96'    = 0x10
            'AES256-CTS-HMAC-SHA1-96-SK' = 0x20
            'FAST-supported'             = 0x10000
            'Compound-identity'          = 0x20000
            'Claims'                     = 0x40000
            'Resource-SID-compression-disabled' = 0x80000
        }
        ConvertFrom-AdsecFlagValue -Value ([long]$Value) -Table $table
    }
}

function Test-AdsecWeakEncryptionType {
    <#
    .SYNOPSIS
    Returns $true when msDS-SupportedEncryptionTypes explicitly allows DES or RC4.

    .DESCRIPTION
    An account with no explicit value is not reported here: what it gets depends on the domain
    controllers' configuration, which a check must look at separately.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object] $Value,

        # Count RC4 as weak as well as DES. On by default.
        [bool] $IncludeRc4 = $true
    )

    if ($null -eq $Value -or [string]$Value -eq '') { return $false }
    $mask = if ($IncludeRc4) { 0x7 } else { 0x3 }
    return [bool]([long]$Value -band $mask)
}

function ConvertFrom-AdsecTrustAttribute {
    <#
    .SYNOPSIS
    Names the flags set in a trustedDomain object's trustAttributes.

    .DESCRIPTION
    Bit values are from MS-ADTS 6.1.6.7.9 (trustAttributes).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [long] $Value
    )

    process {
        $table = [ordered]@{
            NON_TRANSITIVE                          = 0x1
            UPLEVEL_ONLY                            = 0x2
            QUARANTINED_DOMAIN                      = 0x4
            FOREST_TRANSITIVE                       = 0x8
            CROSS_ORGANIZATION                      = 0x10
            WITHIN_FOREST                           = 0x20
            TREAT_AS_EXTERNAL                       = 0x40
            USES_RC4_ENCRYPTION                     = 0x80
            USES_AES_KEYS                           = 0x100
            CROSS_ORGANIZATION_NO_TGT_DELEGATION    = 0x200
            PIM_TRUST                               = 0x400
            CROSS_ORGANIZATION_ENABLE_TGT_DELEGATION = 0x800
            DISABLE_AUTH_TARGET_VALIDATION          = 0x1000
        }
        ConvertFrom-AdsecFlagValue -Value $Value -Table $table
    }
}

function ConvertFrom-AdsecTrustDirection {
    <#
    .SYNOPSIS
    Names a trustDirection value (MS-ADTS 6.1.6.7.12).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [int] $Value
    )

    process {
        switch ($Value) {
            0 { 'Disabled' }
            1 { 'Inbound' }
            2 { 'Outbound' }
            3 { 'Bidirectional' }
            default { "Unknown ($Value)" }
        }
    }
}

function ConvertFrom-AdsecTrustType {
    <#
    .SYNOPSIS
    Names a trustType value (MS-ADTS 6.1.6.7.15).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [int] $Value
    )

    process {
        switch ($Value) {
            1 { 'Downlevel (Windows NT)' }
            2 { 'Uplevel (Active Directory)' }
            3 { 'MIT (Kerberos realm)' }
            4 { 'DCE' }
            5 { 'Microsoft Entra ID' }
            default { "Unknown ($Value)" }
        }
    }
}
