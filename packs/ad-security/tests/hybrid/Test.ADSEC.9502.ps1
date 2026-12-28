function Test-MtAdsecSeamlessSsoWeakEncryption {
    <#
    .SYNOPSIS
    Checks that the AZUREADSSOACC account does not allow RC4 or DES.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9502',
        Title        = 'The seamless SSO account should use AES only',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'Computer',
        Severity     = 'Medium',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.9502' -Rows @() -PassSummary 'This domain does not use seamless single sign-on (no AZUREADSSOACC account).' -FailSummary 'Not applicable.')
    }
    $types = $sso.'msDS-SupportedEncryptionTypes'
    $unset = $null -eq $types -or [string]$types -eq '' -or [long]$types -eq 0
    $rows = if ($unset -or (Test-AdsecWeakEncryptionType -Value $types)) {
        New-AdsecAccountRow -Entry $sso -Column ([ordered]@{ 'Encryption types' = if ($unset) { 'Not set (RC4 by default)' } else { (ConvertFrom-AdsecEncryptionType -Value $types) -join ', ' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9502' -Rows $rows `
        -PassSummary 'Well done. The seamless SSO account allows only AES.' `
        -FailSummary 'The seamless SSO account allows RC4 or DES, or has no encryption types set (RC4 by default).')
}
