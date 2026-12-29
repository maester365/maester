function Test-MtAdsecComputerWithoutPassword {
    <#
    .SYNOPSIS
    Lists enabled computer accounts that have never set a password or may have an empty one.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1011',
        Title        = 'Computer accounts should not be left without a password',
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

    # pwdLastSet 0: no password has been set by the machine. userAccountControl 0x20: PASSWD_NOTREQD.
    $filter = '(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(|(pwdLastSet=0)(userAccountControl:1.2.840.113556.1.4.803:=32)))'
    $rows = foreach ($computer in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'userAccountControl', 'whenCreated', 'objectSid') {
        New-AdsecAccountRow -Entry $computer -Label 'Computer' -Column ([ordered]@{
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $computer.pwdLastSet)
                Flags               = (ConvertFrom-AdsecUserAccountControl -Value ([long]$computer.userAccountControl)) -join ', '
                Created             = Format-AdsecDate (ConvertFrom-AdsecGeneralizedTime $computer.whenCreated) -Empty ''
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1011' -Rows $rows `
        -PassSummary 'Well done. Every enabled computer account has set a password and requires one.' `
        -FailSummary '{0} enabled computer account(s) have never set a password or do not require one.')
}
