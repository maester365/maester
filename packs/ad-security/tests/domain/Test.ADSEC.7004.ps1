function Test-MtAdsecAnonymousNspiAllowed {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not allow anonymous NSPI (address book) access (character 8).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7004',
        Title        = 'Anonymous NSPI access should be blocked',
        Product      = 'ad',
        Feature      = 'domain',
        Area         = 'hardening',
        ResourceType = 'Forest',
        Severity     = 'Medium',
        Mitre        = ('T1087.002'),
        Service      = 'ADSEC.Ldap',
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
    $char = Get-AdsecDsHeuristicChar -Value $value -Position 8
    $rows = if ($char -and $char -ne '0') { [pscustomobject]@{ Setting = 'dSHeuristics'; Value = $value; Meaning = "Character 8 is $($char): anonymous clients can use the NSPI address book interface." } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7004' -Rows $rows `
        -PassSummary 'Well done. Anonymous NSPI access is blocked.' `
        -FailSummary 'Anonymous NSPI (address book) access is allowed in the forest.')
}
