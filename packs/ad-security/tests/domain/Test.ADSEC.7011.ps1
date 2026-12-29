function Test-MtAdsecInconsistentDomainController {
    <#
    .SYNOPSIS
    Lists domain controller accounts whose flags, primary group or site registration do not match.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7011',
        Title        = 'Domain controller accounts should be consistent',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1207'),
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
        # 0x2000 SERVER_TRUST_ACCOUNT (writable DC); 0x4000000 PARTIAL_SECRETS_ACCOUNT (read-only DC).
        $writable = Test-AdsecUacFlag -Entry $dc -Flag 0x2000
        $readOnly = Test-AdsecUacFlag -Entry $dc -Flag 0x4000000
        $group = [string]$dc.primaryGroupID
        $problems = @(
            if ($writable -and $group -ne '516') { "Writable DC flag, but primary group $group instead of Domain Controllers (516)" }
            if ($readOnly -and $group -ne '521') { "Read-only DC flag, but primary group $group instead of Read-only Domain Controllers (521)" }
            if ($group -eq '516' -and -not $writable) { 'Primary group Domain Controllers, but no writable DC flag' }
            if ($group -eq '521' -and -not $readOnly) { 'Primary group Read-only Domain Controllers, but no read-only DC flag' }
            if (-not $dc.serverReferenceBL) { 'No server object in Active Directory Sites and Services' }
            if (Test-AdsecUacFlag -Entry $dc -Flag 0x2) { 'Account is disabled' }
        )
        if ($problems.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $dc -Label 'Domain controller' -Column ([ordered]@{ Problems = $problems -join '; ' })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7011' -Rows $rows `
        -PassSummary 'Well done. Every domain controller account is consistent.' `
        -FailSummary '{0} domain controller account(s) are inconsistent.')
}
