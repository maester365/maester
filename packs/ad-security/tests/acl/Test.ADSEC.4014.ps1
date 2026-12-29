function Test-MtAdsecHiddenPrimaryGroup {
    <#
    .SYNOPSIS
    Lists accounts whose primary group cannot be read, which hides a group membership from reviews.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4014',
        Title        = 'Accounts should not hide their primary group',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1222.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    # Every user, computer and managed service account has a primaryGroupID; it is missing only when it may not be read.
    $filter = '(&(objectClass=user)(!(primaryGroupID=*)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'objectClass', 'objectSid', 'userAccountControl') {
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Type    = Get-AdsecObjectClass -Entry $account
                Enabled = if ($null -eq $account.userAccountControl) { 'Unknown' } elseif (Test-AdsecUacFlag -Entry $account -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4014' -Rows $rows `
        -PassSummary 'Well done. The primary group of every account can be read.' `
        -FailSummary '{0} account(s) hide their primary group from the account this check ran as, so a group membership given through it does not show in reviews.')
}
