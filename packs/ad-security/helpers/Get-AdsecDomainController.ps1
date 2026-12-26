function Get-AdsecDomainController {
    <#
    .SYNOPSIS
    Returns the domain controller computer accounts of the connected domain (writable and read-only),
    read once per connection.

    .DESCRIPTION
    A domain controller is a computer account with SERVER_TRUST_ACCOUNT (0x2000) or, for a read-only DC,
    PARTIAL_SECRETS_ACCOUNT (0x4000000), or a primary group of Domain Controllers (516) or Read-only
    Domain Controllers (521). Each entry has the common attributes below plus IsReadOnly, Sid and
    ShortName (the host name without the domain).
    #>
    [CmdletBinding()]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('DomainControllers')) { return $cache['DomainControllers'] }
    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return }

    $filter = '(&(objectCategory=computer)(|(userAccountControl:1.2.840.113556.1.4.803:=8192)(userAccountControl:1.2.840.113556.1.4.803:=67108864)(primaryGroupID=516)(primaryGroupID=521)))'
    $attributes = 'sAMAccountName', 'dNSHostName', 'userAccountControl', 'primaryGroupID', 'objectSid', 'pwdLastSet',
    'lastLogonTimestamp', 'operatingSystem', 'msDS-SupportedEncryptionTypes', 'msDS-AllowedToActOnBehalfOfOtherIdentity',
    'serverReferenceBL', 'whenCreated'
    $controllers = @(foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes $attributes) {
            $uac = [long]$entry.userAccountControl
            $entry | Add-Member -NotePropertyName IsReadOnly -NotePropertyValue ([bool](($uac -band 0x4000000) -or [string]$entry.primaryGroupID -eq '521')) -Force
            $entry | Add-Member -NotePropertyName Sid -NotePropertyValue ((ConvertTo-AdsecSid -Value $entry.objectSid).Value) -Force
            $short = if ($entry.dNSHostName) { ([string]$entry.dNSHostName -split '\.')[0] } else { ([string]$entry.sAMAccountName).TrimEnd('$') }
            $entry | Add-Member -NotePropertyName ShortName -NotePropertyValue $short -Force
            $entry
        })
    $cache['DomainControllers'] = $controllers
    return $controllers
}

function Get-AdsecFileTimeThreshold {
    <#
    .SYNOPSIS
    Returns the FILETIME value of a moment a number of days ago, for LDAP filters such as (pwdLastSet<=n).
    #>
    [CmdletBinding()]
    [OutputType([long])]
    param(
        [Parameter(Mandatory)]
        [int] $Days
    )

    return [datetime]::UtcNow.AddDays(-$Days).ToFileTimeUtc()
}

function Get-AdsecAllowedToActTrustee {
    <#
    .SYNOPSIS
    Returns the names of the principals that msDS-AllowedToActOnBehalfOfOtherIdentity (a security
    descriptor) allows to delegate to an account, through resource-based constrained delegation.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value -or $Value -isnot [byte[]]) { return }
    $descriptor = Get-AdsecSecurityDescriptor -Bytes $Value
    foreach ($ace in $descriptor.Aces | Where-Object AceQualifier -EQ 'AccessAllowed') {
        Resolve-AdsecSid -Sid $ace.Sid
    }
}

function Get-AdsecSeamlessSsoAccount {
    <#
    .SYNOPSIS
    Returns the computer account that Microsoft Entra seamless single sign-on uses (AZUREADSSOACC), or
    nothing when the domain does not use it.
    #>
    [CmdletBinding()]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return }
    Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=computer)(sAMAccountName=AZUREADSSOACC$))' -Attributes @(
        'sAMAccountName', 'servicePrincipalName', 'pwdLastSet', 'msDS-SupportedEncryptionTypes',
        'msDS-AllowedToActOnBehalfOfOtherIdentity', 'objectSid', 'userAccountControl') | Select-Object -First 1
}
