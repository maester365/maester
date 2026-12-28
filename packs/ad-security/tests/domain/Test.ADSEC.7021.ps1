function Test-MtAdsecBackupAge {
    <#
    .SYNOPSIS
    Lists naming contexts that have never been backed up, or not within ADSEC.BackupDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7021',
        Title        = 'Active Directory should be backed up regularly',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1490'),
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

    $days = Get-AdsecSettingNumber -Name 'ADSEC.BackupDays' -Default 7
    $contexts = [ordered]@{
        Domain        = $context.DefaultNamingContext
        Configuration = $context.ConfigurationNamingContext
        Schema        = $context.SchemaNamingContext
    }
    # The DNS application partitions exist only where AD-integrated DNS is installed.
    foreach ($zone in @(@('DomainDnsZones', "DC=DomainDnsZones,$($context.DefaultNamingContext)"), @('ForestDnsZones', "DC=ForestDnsZones,$($context.RootDomainNamingContext)"))) {
        if (Get-AdsecObjectByDn -DistinguishedName $zone[1] -Attributes 'objectClass') { $contexts[$zone[0]] = $zone[1] }
    }
    $unread = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($name in $contexts.Keys) {
        $metadata = Get-AdsecAttributeMetadata -DistinguishedName $contexts[$name]
        if ($null -eq $metadata) { $unread.Add($name); continue }
        # A backup made through the directory's backup interface updates dSASignature on each naming context.
        $last = if ($metadata['dsasignature']) { $metadata['dsasignature'].Changed } else { $null }
        $age = Get-AdsecAgeDays $last
        if ($null -ne $age -and $age -le $days) { continue }
        [pscustomobject]@{
            _Ids                 = @($contexts[$name])
            'Naming context'     = $name
            'Last backup'        = Format-AdsecDate $last
            'Age (days)'         = $age
            'Distinguished name' = $contexts[$name]
        }
    }
    if ($unread.Count -eq $contexts.Count) { return (Complete-AdsecInvestigate -Reason 'The replication metadata of the naming contexts could not be read, so backup times could not be checked.') }
    $note = if ($unread.Count -gt 0) { "The replication metadata of $($unread -join ', ') could not be read, so their backups were not checked." }
    return (Complete-AdsecCheck -TestId 'ADSEC.7021' -Rows $rows -Note $note -NoSort `
        -PassSummary "Well done. Every naming context has been backed up within the last $days days." `
        -FailSummary "{0} naming context(s) have never been backed up, or not within the last $days days.")
}
