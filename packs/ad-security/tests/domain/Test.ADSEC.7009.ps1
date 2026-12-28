function Test-MtAdsecDomainControllerNotSignedIn {
    <#
    .SYNOPSIS
    Lists domain controller accounts that have not signed in for 45 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7009',
        Title        = 'Every domain controller should have signed in to the domain recently',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $controllers = @(Get-AdsecDomainController)
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller computer account could be read.') }
    $rows = foreach ($dc in $controllers) {
        $last = ConvertFrom-AdsecFileTime $dc.lastLogonTimestamp
        $age = Get-AdsecAgeDays $last
        if ($null -ne $age -and $age -le 45) { continue }
        New-AdsecAccountRow -Entry $dc -Label 'Domain controller' -Column ([ordered]@{ 'Last sign-in' = Format-AdsecDate $last; 'Read-only' = if ($dc.IsReadOnly) { 'Yes' } else { 'No' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7009' -Rows $rows `
        -PassSummary 'Well done. Every domain controller has signed in to the domain in the last 45 days.' `
        -FailSummary '{0} domain controller account(s) have not signed in to the domain for more than 45 days.')
}
