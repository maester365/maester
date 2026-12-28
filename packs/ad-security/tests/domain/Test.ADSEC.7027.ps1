function Test-MtAdsecRecycleBinDisabled {
    <#
    .SYNOPSIS
    Checks that the Recycle Bin optional feature is enabled in the forest.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7027',
        Title        = 'The Active Directory Recycle Bin should be enabled',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1485'),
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

    $entry = Get-AdsecObjectByDn -DistinguishedName "CN=Partitions,$($context.ConfigurationNamingContext)" -Attributes 'msDS-EnabledFeature'
    if ($null -eq $entry) { return (Complete-AdsecInvestigate -Reason 'The forest Partitions container could not be read.') }
    $enabled = @($entry.'msDS-EnabledFeature' | Where-Object { [string]$_ -like 'CN=Recycle Bin Feature,*' })
    $rows = if ($enabled.Count -eq 0) { [pscustomobject]@{ Feature = 'Recycle Bin'; State = 'Not enabled' } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7027' -Rows $rows `
        -PassSummary 'Well done. The Active Directory Recycle Bin is enabled.' `
        -FailSummary 'The Active Directory Recycle Bin is not enabled in the forest.')
}
