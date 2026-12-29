function Test-MtAdsecStaleBuiltinAdminPassword {
    <#
    .SYNOPSIS
    Checks that the built-in domain Administrator password is younger than ADSEC.AdminPasswordDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1014',
        Title        = 'The built-in Administrator password should be changed regularly',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.AdminPasswordDays' -Default 1095
    $admin = Get-AdsecObjectByRid -Rid 500 -Attributes 'pwdLastSet', 'lastLogonTimestamp', 'userAccountControl'
    if ($null -eq $admin) { return (Complete-AdsecInvestigate -Reason 'The built-in Administrator account (relative ID 500) could not be read.') }
    $set = ConvertFrom-AdsecFileTime $admin.pwdLastSet
    $age = Get-AdsecAgeDays $set
    $rows = if ($null -eq $age -or $age -gt $days) {
        New-AdsecAccountRow -Entry $admin -Column ([ordered]@{
                'Password last set' = Format-AdsecDate $set
                'Age (days)'        = $age
                Enabled             = if (Test-AdsecUacFlag -Entry $admin -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1014' -Rows $rows `
        -PassSummary "Well done. The built-in Administrator password was changed in the last $days days." `
        -FailSummary "The built-in Administrator password has not been changed in more than $days days.")
}
