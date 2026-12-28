function Test-MtAdsecServiceAccountWithoutAes {
    <#
    .SYNOPSIS
    Lists enabled user accounts with an SPN whose Kerberos encryption types do not include AES.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2009',
        Title        = 'User accounts with service principal names should support AES',
        Product      = 'ad',
        Feature      = 'service-principal-names',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558.003'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $filter = '(&(objectCategory=person)(objectClass=user)(servicePrincipalName=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'msDS-SupportedEncryptionTypes', 'servicePrincipalName', 'pwdLastSet', 'objectSid') {
        $types = $account.'msDS-SupportedEncryptionTypes'
        # 0x8 AES128 and 0x10 AES256.
        if ($null -ne $types -and [string]$types -ne '' -and ([long]$types -band 0x18)) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Encryption types'  = if ($null -eq $types -or [string]$types -eq '' -or [long]$types -eq 0) { 'Not set (RC4 tickets by default)' } else { (ConvertFrom-AdsecEncryptionType -Value $types) -join ', ' }
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
                SPNs                = Format-AdsecList -Value @($account.servicePrincipalName) -Max 3
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2009' -Rows $rows `
        -PassSummary 'Well done. Every enabled user account with an SPN allows AES.' `
        -FailSummary '{0} enabled user account(s) with an SPN get RC4-encrypted service tickets, which are much faster to crack (Kerberoasting).')
}
