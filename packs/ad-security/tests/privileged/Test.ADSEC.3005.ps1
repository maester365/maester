function Test-MtAdsecOrphanedAdminCount {
    <#
    .SYNOPSIS
    Lists users and groups with adminCount=1 that are no longer in a Tier 0 group.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3005',
        Title        = 'Accounts that are no longer privileged should not keep adminCount',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read.') }
    $filter = '(&(adminCount=1)(|(objectClass=user)(objectClass=group)))'
    $rows = foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'objectSid', 'objectClass', 'whenChanged') {
        $sid = (ConvertTo-AdsecSid -Value $entry.objectSid).Value
        if (-not $sid -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged)) { continue }
        New-AdsecAccountRow -Entry $entry -Label 'Object' -Column ([ordered]@{
                Type            = Get-AdsecObjectClass -Entry $entry
                'Last changed'  = Format-AdsecDate (ConvertFrom-AdsecGeneralizedTime $entry.whenChanged) -Empty ''
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3005' -Rows $rows `
        -PassSummary 'Well done. Every object with adminCount=1 is still in a privileged group.' `
        -FailSummary '{0} object(s) have adminCount=1 but are no longer in a privileged group.')
}
