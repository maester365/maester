function Test-MtAdsecSeamlessSsoKeyAge {
    <#
    .SYNOPSIS
    Checks that the AZUREADSSOACC account password was changed in the last 30 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9501',
        Title        = 'The seamless SSO account key should be rolled over regularly',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'Computer',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558.002'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.9501' -Rows @() -PassSummary 'This domain does not use seamless single sign-on (no AZUREADSSOACC account).' -FailSummary 'Not applicable.')
    }
    $set = ConvertFrom-AdsecFileTime $sso.pwdLastSet
    $age = Get-AdsecAgeDays $set
    $rows = if ($null -eq $age -or $age -gt 30) { New-AdsecAccountRow -Entry $sso -Column ([ordered]@{ 'Password last set' = Format-AdsecDate $set; 'Age (days)' = $age }) }
    return (Complete-AdsecCheck -TestId 'ADSEC.9501' -Rows $rows `
        -PassSummary 'Well done. The seamless SSO account key was rolled over in the last 30 days.' `
        -FailSummary 'The seamless SSO account key has not been rolled over in the last 30 days.')
}
