function Test-MtAdsecReversibleEncryption {
    <#
    .SYNOPSIS
    Checks that no enabled user or computer account stores its password with reversible encryption.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1002',
        Title        = 'Accounts should not store passwords with reversible encryption',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003.006', 'T1003.003'),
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

    # userAccountControl 0x80 (128) is ENCRYPTED_TEXT_PWD_ALLOWED.
    $filter = '(&(|(&(objectCategory=person)(objectClass=user))(objectCategory=computer))(userAccountControl:1.2.840.113556.1.4.803:=128)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'objectSid', 'objectClass') {
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ Type = Get-AdsecObjectClass -Entry $account; 'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet) })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1002' -Rows $rows `
        -PassSummary 'Well done. No enabled user or computer account stores its password with reversible encryption.' `
        -FailSummary '{0} enabled account(s) store their password with reversible encryption.')
}
