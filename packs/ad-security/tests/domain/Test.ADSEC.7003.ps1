function Test-MtAdsecAnonymousLdapAllowed {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not allow anonymous LDAP operations (character 7).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7003',
        Title        = 'Anonymous LDAP operations should be blocked',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'access-control',
        ResourceType = 'Tenant',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1087.002'),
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

    $value = Get-AdsecDsHeuristic
    if ($null -eq $value) { return (Complete-AdsecInvestigate -Reason 'The dSHeuristics value could not be read.') }
    $rows = if ((Get-AdsecDsHeuristicChar -Value $value -Position 7) -eq '2') { [pscustomobject]@{ Setting = 'dSHeuristics'; Value = $value; Meaning = 'Character 7 is 2: anonymous users can run LDAP operations, limited only by permissions.' } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7003' -Rows $rows `
        -PassSummary 'Well done. Anonymous LDAP operations are blocked.' `
        -FailSummary 'Anonymous LDAP operations are allowed in the forest.')
}
