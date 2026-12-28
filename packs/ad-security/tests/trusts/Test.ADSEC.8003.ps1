function Test-MtAdsecForestTrustSidHistory {
    <#
    .SYNOPSIS
    Lists outbound or two-way forest trusts that treat the other forest as external, so SID history is accepted.
    #>
    [MaesterTest(
        Id           = 'ADSEC.8003',
        Title        = 'Outbound forest trusts should not accept SID history',
        Product      = 'ad',
        Feature      = 'trusts',
        Area         = 'privileged-access',
        ResourceType = 'Trust',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1134.005'),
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

    $trusts = Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=trustedDomain)' -Attributes 'trustPartner', 'trustAttributes', 'trustDirection', 'flatName'
    $rows = foreach ($trust in $trusts) {
        $attributes = if ($trust.trustAttributes) { [long]$trust.trustAttributes } else { 0 }
        $direction = if ($trust.trustDirection) { [long]$trust.trustDirection } else { 0 }
        # 0x8 FOREST_TRANSITIVE and 0x40 TREAT_AS_EXTERNAL; direction 2 is outbound (this domain trusts the other), 3 is two-way.
        if (-not (($attributes -band 0x8) -and ($attributes -band 0x40) -and ($direction -band 0x2))) { continue }
        [pscustomobject]@{
            _Ids       = @($trust.DistinguishedName, [string]$trust.trustPartner, [string]$trust.flatName)
            Trust      = $trust.trustPartner
            Direction  = ConvertFrom-AdsecTrustDirection -Value $direction
            Attributes = (ConvertFrom-AdsecTrustAttribute -Value $attributes) -join ', '
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.8003' -Rows $rows `
        -PassSummary 'Well done. No outbound forest trust accepts SID history from the other forest.' `
        -FailSummary '{0} outbound forest trust(s) accept SID history, so accounts of the other forest can claim group memberships in this one.')
}
