function Test-MtAdsecDesEncryption {
    <#
    .SYNOPSIS
    Checks that no enabled account is set to use DES keys for Kerberos.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1003',
        Title        = 'Accounts should not use DES encryption for Kerberos',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    # userAccountControl 0x200000 is USE_DES_KEY_ONLY; msDS-SupportedEncryptionTypes bits 0x1 and 0x2 are the DES types.
    $filter = '(&(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(|(userAccountControl:1.2.840.113556.1.4.803:=2097152)(msDS-SupportedEncryptionTypes:1.2.840.113556.1.4.804:=3)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'userAccountControl', 'msDS-SupportedEncryptionTypes', 'objectSid') {
        $reasons = @()
        if (Test-AdsecUacFlag -Entry $account -Flag 0x200000) { $reasons += 'Use only DES keys (USE_DES_KEY_ONLY)' }
        if (Test-AdsecWeakEncryptionType -Value $account.'msDS-SupportedEncryptionTypes' -IncludeRc4 $false) { $reasons += 'Encryption types allow DES' }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Reason             = $reasons -join '; '
                'Encryption types' = (ConvertFrom-AdsecEncryptionType -Value $account.'msDS-SupportedEncryptionTypes') -join ', '
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1003' -Rows $rows `
        -PassSummary 'Well done. No enabled account is set to use DES for Kerberos.' `
        -FailSummary '{0} enabled account(s) are set to use DES for Kerberos.')
}
