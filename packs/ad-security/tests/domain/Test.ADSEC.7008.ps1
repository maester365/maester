function Test-MtAdsecSmartCardRotation {
    <#
    .SYNOPSIS
    Checks that the domain rotates the hidden passwords of smart-card-only accounts.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7008',
        Title        = 'Passwords of smart-card-only accounts should rotate automatically',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1550.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $filter = '(&(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=262144)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $smartCard = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'objectSid')
    if ($smartCard.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.7008' -Rows @() -PassSummary 'No enabled account requires a smart card, so rotation is not needed.' -FailSummary 'Not applicable.')
    }
    $domain = Get-AdsecDomainObject
    if ($null -eq $domain) { return (Complete-AdsecInvestigate -Reason 'The domain object could not be read.') }
    $rows = if ($domain.ExpirePasswordsOnSmartCardOnly -ne $true) {
        [pscustomobject]@{
            Setting                       = 'msDS-ExpirePasswordsOnSmartCardOnlyAccounts'
            Value                         = if ($null -eq $domain.ExpirePasswordsOnSmartCardOnly) { 'Not set' } else { 'FALSE' }
            'Smart-card-only accounts'    = $smartCard.Count
            'Domain functional level'     = ConvertFrom-AdsecFunctionalLevel -Value $domain.FunctionalLevel
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7008' -Rows $rows `
        -PassSummary 'Well done. The domain rotates the hidden passwords of smart-card-only accounts.' `
        -FailSummary 'The domain does not rotate the hidden passwords of its smart-card-only accounts.')
}
