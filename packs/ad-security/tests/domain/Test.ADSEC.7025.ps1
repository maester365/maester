function Test-MtAdsecDoListObject {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not turn on List Object mode (character 3).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7025',
        Title        = 'List Object mode should not be turned on',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1564'),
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
    $rows = if ((Get-AdsecDsHeuristicChar -Value $value -Position 3) -eq '1') { [pscustomobject]@{ Setting = 'fDoListObject'; Value = $value; Meaning = 'Character 3 is 1: objects are hidden from anyone without the List Object permission on them.' } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7025' -Rows $rows `
        -PassSummary 'Well done. List Object mode is off.' `
        -FailSummary 'List Object mode is turned on in the forest.')
}
