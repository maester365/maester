function Test-MtAdsecSeamlessSsoResourceDelegation {
    <#
    .SYNOPSIS
    Checks that msDS-AllowedToActOnBehalfOfOtherIdentity is empty on the AZUREADSSOACC account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9503',
        Title        = 'The seamless SSO account should not allow resource-based constrained delegation',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'Computer',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558'),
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

    $sso = Get-AdsecSeamlessSsoAccount
    if ($null -eq $sso) {
        return (Complete-AdsecCheck -TestId 'ADSEC.9503' -Rows @() -PassSummary 'This domain does not use seamless single sign-on (no AZUREADSSOACC account).' -FailSummary 'Not applicable.')
    }
    $rows = if ($null -ne $sso.'msDS-AllowedToActOnBehalfOfOtherIdentity') {
        $trustees = @(Get-AdsecAllowedToActTrustee -Value $sso.'msDS-AllowedToActOnBehalfOfOtherIdentity')
        New-AdsecAccountRow -Entry $sso -Column ([ordered]@{ 'Allowed to delegate' = if ($trustees.Count) { Format-AdsecList -Value $trustees } else { '(set, no allow entries)' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9503' -Rows $rows `
        -PassSummary 'Well done. The seamless SSO account does not allow resource-based constrained delegation.' `
        -FailSummary 'The seamless SSO account allows resource-based constrained delegation, so the principals listed can get tickets for it as any user.')
}
