function Test-MtAdsecDelegationToSeamlessSso {
    <#
    .SYNOPSIS
    Lists accounts whose constrained delegation targets the AZUREADSSOACC account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9504',
        Title        = 'No account should be allowed to delegate to the seamless SSO account',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.9504' -Rows @() -PassSummary 'This domain does not use seamless single sign-on (no AZUREADSSOACC account).' -FailSummary 'Not applicable.')
    }
    $spns = [System.Collections.Generic.HashSet[string]]::new([string[]]@($sso.servicePrincipalName | Where-Object { $_ }), [System.StringComparer]::OrdinalIgnoreCase)
    $filter = '(|(msDS-AllowedToDelegateTo=*autologon.microsoftazuread-sso.com*)(msDS-AllowedToDelegateTo=*azureadssoacc*))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'msDS-AllowedToDelegateTo', 'userAccountControl', 'objectSid') {
        $targets = @(@($account.'msDS-AllowedToDelegateTo') | Where-Object { $spns.Contains($_) -or $_ -match 'autologon\.microsoftazuread-sso\.com|azureadssoacc' })
        if ($targets.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Targets                       = Format-AdsecList -Value $targets
                'Any authentication protocol' = if (Test-AdsecUacFlag -Entry $account -Flag 0x1000000) { 'Yes' } else { 'No' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9504' -Rows $rows `
        -PassSummary 'Well done. No account can delegate to the seamless SSO account.' `
        -FailSummary '{0} account(s) can delegate to the seamless SSO account, so they can obtain tickets that Entra ID accepts for other users.')
}
