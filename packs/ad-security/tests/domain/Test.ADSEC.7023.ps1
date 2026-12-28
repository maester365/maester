function Test-MtAdsecTombstoneLifetime {
    <#
    .SYNOPSIS
    Checks that the forest tombstone lifetime, and the deleted object lifetime when the Recycle Bin is enabled, are at least 180 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7023',
        Title        = 'The tombstone and deleted object lifetimes should be at least 180 days',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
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

    $entry = Get-AdsecObjectByDn -DistinguishedName "CN=Directory Service,CN=Windows NT,CN=Services,$($context.ConfigurationNamingContext)" -Attributes 'tombstoneLifetime', 'msDS-deletedObjectLifetime'
    if ($null -eq $entry) { return (Complete-AdsecInvestigate -Reason 'The Directory Service object in the configuration partition could not be read.') }
    $value = if ($entry.tombstoneLifetime) { [int]$entry.tombstoneLifetime } else { $null }
    # When the attribute is not set, domain controllers use 60 days.
    $effective = if ($value) { $value } else { 60 }
    $partitions = Get-AdsecObjectByDn -DistinguishedName "CN=Partitions,$($context.ConfigurationNamingContext)" -Attributes 'msDS-EnabledFeature'
    $recycleBin = $partitions -and @($partitions.'msDS-EnabledFeature' | Where-Object { [string]$_ -like 'CN=Recycle Bin Feature,*' }).Count -gt 0
    # With the Recycle Bin, deleted objects stay restorable for the deleted object lifetime, which defaults to the tombstone lifetime.
    $deletedValue = if ($entry.'msDS-deletedObjectLifetime') { [int]$entry.'msDS-deletedObjectLifetime' } else { $null }
    $deleted = if ($deletedValue) { $deletedValue } else { $effective }
    $rows = @(
        if ($effective -lt 180) {
            [pscustomobject]@{ Setting = 'tombstoneLifetime'; Value = if ($value) { "$value days" } else { 'Not set (60 days)' }; Expected = '180 days or more' }
        }
        if ($recycleBin -and $deleted -lt 180) {
            [pscustomobject]@{ Setting = 'msDS-deletedObjectLifetime'; Value = if ($deletedValue) { "$deletedValue days" } else { "Not set (the tombstone lifetime, $effective days)" }; Expected = '180 days or more' }
        }
    )
    $state = if ($recycleBin) { "The tombstone lifetime is $effective days and the deleted object lifetime $deleted days." } else { "The tombstone lifetime is $effective days; the Recycle Bin is not enabled, so there is no deleted object lifetime." }
    return (Complete-AdsecCheck -TestId 'ADSEC.7023' -Rows $rows -NoSort `
        -PassSummary "Well done. $state" `
        -FailSummary "{0} lifetime setting(s) are shorter than 180 days. $state")
}
