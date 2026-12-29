function Test-MtAdsecRemoteAccessGroupMembers {
    <#
    .SYNOPSIS
    Lists members of the Distributed COM Users and Performance Log Users groups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3014',
        Title        = 'Distributed COM Users and Performance Log Users should be empty',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'access-control',
        ResourceType = 'Group',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1021.003'),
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

    $groups = [ordered]@{ 'S-1-5-32-562' = 'Distributed COM Users'; 'S-1-5-32-559' = 'Performance Log Users' }
    $rows = foreach ($sid in $groups.Keys) {
        $group = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(objectSid=$sid)" -Attributes 'member' | Select-Object -First 1
        foreach ($dn in @($group.member | Where-Object { $_ })) {
            [pscustomobject]@{ _Ids = @($dn); Group = $groups[$sid]; Member = Get-AdsecDnLabel -DistinguishedName $dn; 'Distinguished name' = $dn }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3014' -Rows $rows `
        -PassSummary 'Well done. Distributed COM Users and Performance Log Users are empty.' `
        -FailSummary '{0} direct member(s) of Distributed COM Users or Performance Log Users can start code remotely on domain controllers.')
}
