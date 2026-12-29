function Test-MtAdsecLegacyLapsConfidential {
    <#
    .SYNOPSIS
    Checks that the ms-Mcs-AdmPwd schema attribute, if present, is marked confidential.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7013',
        Title        = 'The legacy LAPS password attribute should be confidential',
        Product      = 'ad',
        Feature      = 'schema',
        Area         = 'access-control',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1552'),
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

    $attribute = Get-AdsecObjectByDn -DistinguishedName "CN=ms-Mcs-AdmPwd,$($context.SchemaNamingContext)" -Attributes 'searchFlags'
    if ($null -eq $attribute) {
        return (Complete-AdsecCheck -TestId 'ADSEC.7013' -Rows @() -PassSummary 'The legacy LAPS schema extension (ms-Mcs-AdmPwd) is not installed.' -FailSummary 'Not applicable.')
    }
    $flags = if ($attribute.searchFlags) { [long]$attribute.searchFlags } else { 0 }
    # searchFlags 0x80 is CONFIDENTIAL; 0x200 is RODC_FILTERED.
    $rows = if (-not ($flags -band 0x80)) {
        [pscustomobject]@{ Attribute = 'ms-Mcs-AdmPwd'; searchFlags = $flags; Confidential = 'No'; 'Filtered from RODCs' = if ($flags -band 0x200) { 'Yes' } else { 'No' } }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7013' -Rows $rows `
        -PassSummary 'Well done. The legacy LAPS password attribute is marked confidential.' `
        -FailSummary 'The legacy LAPS password attribute is not marked confidential, so local administrator passwords may be readable by many users.')
}
