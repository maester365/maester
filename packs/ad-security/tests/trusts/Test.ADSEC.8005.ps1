function Test-MtAdsecTrustWeakProtocol {
    <#
    .SYNOPSIS
    Lists external and forest trusts that are downlevel (Windows NT 4.0 style) or do not support AES Kerberos encryption.
    #>
    [MaesterTest(
        Id           = 'ADSEC.8005',
        Title        = 'Trusts should support AES and should not be downlevel',
        Product      = 'ad',
        Feature      = 'trusts',
        Area         = 'authentication',
        ResourceType = 'Trust',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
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

    $trusts = Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=trustedDomain)' -Attributes 'trustPartner', 'trustAttributes', 'trustDirection', 'trustType', 'flatName', 'msDS-SupportedEncryptionTypes'
    $rows = foreach ($trust in $trusts) {
        $attributes = if ($trust.trustAttributes) { [long]$trust.trustAttributes } else { 0 }
        $type = if ($trust.trustType) { [long]$trust.trustType } else { 0 }
        # 0x20 WITHIN_FOREST: trusts inside the forest are left out.
        if ($attributes -band 0x20) { continue }
        $problem = if ($type -eq 1) { 'Downlevel trust (Windows NT 4.0 style): it uses NTLM and cannot use Kerberos.' }
        elseif ($type -eq 2) {
            $types = if ($trust.'msDS-SupportedEncryptionTypes') { [long]$trust.'msDS-SupportedEncryptionTypes' } else { 0 }
            # 0x8 AES128, 0x10 AES256.
            if (-not ($types -band 0x18)) { 'AES is not enabled on the trust, so tickets across it use RC4.' }
        }
        if (-not $problem) { continue }
        [pscustomobject]@{
            _Ids      = @($trust.DistinguishedName, [string]$trust.trustPartner, [string]$trust.flatName)
            Trust     = $trust.trustPartner
            Kind      = if ($attributes -band 0x8) { 'Forest' } else { 'External' }
            Direction = ConvertFrom-AdsecTrustDirection -Value $(if ($trust.trustDirection) { [long]$trust.trustDirection } else { 0 })
            Problem   = $problem
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.8005' -Rows $rows `
        -PassSummary 'Well done. Every external and forest trust supports AES and none is downlevel.' `
        -FailSummary '{0} trust(s) are downlevel or do not support AES.')
}
