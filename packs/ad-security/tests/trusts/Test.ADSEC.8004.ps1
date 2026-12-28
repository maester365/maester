function Test-MtAdsecTrustSelectiveAuthentication {
    <#
    .SYNOPSIS
    Lists outbound external and forest trusts that do not use selective authentication.
    #>
    [MaesterTest(
        Id           = 'ADSEC.8004',
        Title        = 'Trusts with other organisations should use selective authentication',
        Product      = 'ad',
        Feature      = 'trusts',
        Area         = 'external-access',
        ResourceType = 'Trust',
        Severity     = 'Low',
        UserImpact   = 'Medium',
        ImplementationCost = 'Low',
        Mitre        = ('T1199'),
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

    $trusts = Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=trustedDomain)' -Attributes 'trustPartner', 'trustAttributes', 'trustDirection', 'trustType', 'flatName'
    $rows = foreach ($trust in $trusts) {
        $attributes = if ($trust.trustAttributes) { [long]$trust.trustAttributes } else { 0 }
        $direction = if ($trust.trustDirection) { [long]$trust.trustDirection } else { 0 }
        $type = if ($trust.trustType) { [long]$trust.trustType } else { 0 }
        # Only Windows trusts (type 1 downlevel, 2 uplevel) that let the other side's users in (outbound, direction bit 0x2).
        if ($type -notin 1, 2 -or -not ($direction -band 2)) { continue }
        # 0x20 WITHIN_FOREST: trusts inside the forest cannot use selective authentication. 0x10 CROSS_ORGANIZATION is selective authentication.
        if (($attributes -band 0x20) -or ($attributes -band 0x10)) { continue }
        [pscustomobject]@{
            _Ids      = @($trust.DistinguishedName, [string]$trust.trustPartner, [string]$trust.flatName)
            Trust     = $trust.trustPartner
            Kind      = if ($attributes -band 0x8) { 'Forest' } else { 'External' }
            Direction = ConvertFrom-AdsecTrustDirection -Value $direction
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.8004' -Rows $rows `
        -PassSummary 'Well done. Every outbound external or forest trust uses selective authentication.' `
        -FailSummary '{0} outbound external or forest trust(s) give every account of the other domain access to this domain (no selective authentication).')
}
