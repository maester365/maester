function Test-MtAdsecStaleComputerPassword {
    <#
    .SYNOPSIS
    Lists enabled computer accounts whose password is older than ADSEC.ComputerPasswordDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1010',
        Title        = 'Computer accounts should change their password regularly',
        Product      = 'ad',
        Feature      = 'computers',
        Area         = 'authentication',
        ResourceType = 'Computer',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.ComputerPasswordDays' -Default 45
    $threshold = Get-AdsecFileTimeThreshold -Days $days
    # The seamless single sign-on account is checked by ADSEC.9501.
    $filter = "(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(sAMAccountName=AZUREADSSOACC$))(pwdLastSet>=1)(pwdLastSet<=$threshold))"
    $rows = foreach ($computer in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'lastLogonTimestamp', 'operatingSystem', 'objectSid') {
        New-AdsecAccountRow -Entry $computer -Label 'Computer' -Column ([ordered]@{
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $computer.pwdLastSet)
                'Last sign-in'      = Format-AdsecDate (ConvertFrom-AdsecFileTime $computer.lastLogonTimestamp)
                'Operating system'  = $computer.operatingSystem
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1010' -Rows $rows `
        -PassSummary "Well done. Every enabled computer account has changed its password in the last $days days." `
        -FailSummary "{0} enabled computer account(s) have not changed their password in more than $days days.")
}
