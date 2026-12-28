function Test-MtAdsecUnsupportedOperatingSystem {
    <#
    .SYNOPSIS
    Lists enabled computer accounts that report Windows NT 4.0, Windows 8.1, Windows Server 2012 R2 or older.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1012',
        Title        = 'Computers should run a supported version of Windows',
        Product      = 'ad',
        Feature      = 'computers',
        Area         = 'devices',
        ResourceType = 'Computer',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'High',
        Mitre        = ('T1210'),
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

    # operatingSystemVersion 4.x is Windows NT 4.0; 5.x and 6.x are Windows XP / Server 2003 to Windows 8.1 / Server 2012 R2, all out of support.
    $filter = '(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(|(operatingSystemVersion=4.*)(operatingSystemVersion=5.*)(operatingSystemVersion=6.*)(operatingSystem=Windows NT*)))'
    $rows = foreach ($computer in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'operatingSystem', 'operatingSystemVersion', 'lastLogonTimestamp', 'objectSid') {
        New-AdsecAccountRow -Entry $computer -Label 'Computer' -Column ([ordered]@{
                'Operating system' = $computer.operatingSystem
                Version            = $computer.operatingSystemVersion
                'Last sign-in'     = Format-AdsecDate (ConvertFrom-AdsecFileTime $computer.lastLogonTimestamp)
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1012' -Rows $rows `
        -PassSummary 'Well done. No enabled computer account reports Windows 8.1, Windows Server 2012 R2 or older.' `
        -FailSummary '{0} enabled computer account(s) report a version of Windows that no longer gets security updates.')
}
