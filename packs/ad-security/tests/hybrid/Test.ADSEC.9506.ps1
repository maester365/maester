function Test-MtAdsecTier0Synchronized {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts that carry the Microsoft Entra Connect anchor (mS-DS-ConsistencyGuid), a sign that they are synchronised to Microsoft Entra ID.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9506',
        Title        = 'Privileged accounts should not be synchronised to Microsoft Entra ID',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1078.004'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Hybrid')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'mS-DS-ConsistencyGuid', 'userPrincipalName') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        $anchor = $account.'mS-DS-ConsistencyGuid'
        if ($null -eq $anchor -or @($anchor).Count -eq 0) { continue }
        $guid = ConvertTo-AdsecGuid -Value $anchor
        $guid = if ($guid) { $guid.ToString() } else { 'Set' }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through'      = $account.Via
                'User principal name' = $account.userPrincipalName
                'Sync anchor'         = $guid
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9506' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account carries the Microsoft Entra Connect sync anchor.' `
        -FailSummary '{0} enabled Tier 0 user account(s) carry the Microsoft Entra Connect sync anchor, so they are probably synchronised to Microsoft Entra ID. Confirm in Entra ID.')
}
