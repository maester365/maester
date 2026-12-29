function Test-MtAdsecUserPasswordAttribute {
    <#
    .SYNOPSIS
    Checks that no account has a value in userPassword, unixUserPassword or msSFU30Password.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1007',
        Title        = 'Accounts should not have a password stored in a readable attribute',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1552'),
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

    # Only the presence of the attributes is reported; their values are never read into the result.
    $attributes = 'userPassword', 'unixUserPassword', 'msSFU30Password'
    $filter = '(&(objectClass=user)(|(userPassword=*)(unixUserPassword=*)(msSFU30Password=*)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes (@('sAMAccountName', 'objectSid', 'userAccountControl') + $attributes)) {
        $set = @($attributes | Where-Object { $null -ne $account.$_ })
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Attributes = $set -join ', '
                Enabled    = if (Test-AdsecUacFlag -Entry $account -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1007' -Rows $rows `
        -PassSummary 'Well done. No account has a value in userPassword, unixUserPassword or msSFU30Password.' `
        -FailSummary '{0} account(s) have a value in a password attribute that other users may be able to read.')
}
