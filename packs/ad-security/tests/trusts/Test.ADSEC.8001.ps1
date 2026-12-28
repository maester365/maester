function Test-MtAdsecStaleTrustPassword {
    <#
    .SYNOPSIS
    Lists inter-domain trust accounts whose password is older than 45 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.8001',
        Title        = 'Trust passwords should change regularly',
        Product      = 'ad',
        Feature      = 'trusts',
        Area         = 'external-access',
        ResourceType = 'Trust',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1199'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Trusts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    # userAccountControl 0x800 (2048) is INTERDOMAIN_TRUST_ACCOUNT.
    $filter = '(&(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=2048))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'objectSid') {
        $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
        $age = Get-AdsecAgeDays $set
        if ($null -ne $age -and $age -le 45) { continue }
        New-AdsecAccountRow -Entry $account -Label 'Trust account' -Column ([ordered]@{ 'Password last set' = Format-AdsecDate $set; 'Age (days)' = $age })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.8001' -Rows $rows `
        -PassSummary 'Well done. Every trust account has changed its password in the last 45 days.' `
        -FailSummary '{0} trust account(s) have not changed their password for more than 45 days.')
}
