function Test-MtAdsecTrustTgtDelegation {
    <#
    .SYNOPSIS
    Lists trusts with the attribute that allows ticket-granting tickets to be delegated across the trust.
    #>
    [MaesterTest(
        Id           = 'ADSEC.8002',
        Title        = 'Forest trusts should not allow TGT delegation',
        Product      = 'ad',
        Feature      = 'trusts',
        Area         = 'external-access',
        ResourceType = 'Trust',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558'),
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
        # 0x800 is CROSS_ORGANIZATION_ENABLE_TGT_DELEGATION.
        if (-not ($attributes -band 0x800)) { continue }
        [pscustomobject]@{
            _Ids        = @($trust.DistinguishedName, [string]$trust.trustPartner, [string]$trust.flatName)
            Trust       = $trust.trustPartner
            Direction   = ConvertFrom-AdsecTrustDirection -Value ([long]$trust.trustDirection)
            Attributes  = (ConvertFrom-AdsecTrustAttribute -Value $attributes) -join ', '
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.8002' -Rows $rows `
        -PassSummary 'Well done. No trust allows ticket-granting tickets to be delegated across it.' `
        -FailSummary '{0} trust(s) allow ticket-granting tickets to be delegated across the trust.')
}
