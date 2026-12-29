function Test-MtAdsecUniquenessCheckDisabled {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not turn off the UPN and SPN uniqueness checks (character 21).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7005',
        Title        = 'UPN and SPN uniqueness checks should be on',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558'),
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
    $char = Get-AdsecDsHeuristicChar -Value $value -Position 21
    $rows = if ($char -and $char -ne '0') { [pscustomobject]@{ Setting = 'dSHeuristics'; Value = $value; Meaning = "Character 21 is $($char): domain controllers do not reject duplicate user principal names and/or service principal names." } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7005' -Rows $rows `
        -PassSummary 'Well done. Domain controllers check that UPNs and SPNs are unique.' `
        -FailSummary 'The UPN and/or SPN uniqueness checks are turned off in the forest.')
}
