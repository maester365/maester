function Test-MtAdsecAdminSdHolderChange {
    <#
    .SYNOPSIS
    Checks whether the permissions of the AdminSDHolder object changed within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9004',
        Title        = 'AdminSDHolder permissions should not have changed recently',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1222.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $window = Get-AdsecChangeWindow
    $dn = "CN=AdminSDHolder,CN=System,$($context.DefaultNamingContext)"
    $metadata = Get-AdsecAttributeMetadata -DistinguishedName $dn
    if ($null -eq $metadata -or -not $metadata.ContainsKey('ntsecuritydescriptor')) { return (Complete-AdsecInvestigate -Reason "The replication metadata of $dn could not be read.") }
    $change = $metadata['ntsecuritydescriptor']
    $rows = if ($change.Changed -and $change.Changed -ge $window.Since) {
        [pscustomobject]@{ _Ids = @($dn); Object = 'AdminSDHolder'; Changed = Format-AdsecDate -Date $change.Changed; 'Changes so far' = $change.Version; 'Originating DC' = $change.OriginatingDc }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9004' -Rows $rows `
        -PassSummary "Well done. AdminSDHolder's permissions last changed on $(Format-AdsecDate -Date $change.Changed), before the last $($window.Days) days." `
        -FailSummary "AdminSDHolder's permissions changed in the last $($window.Days) days. Confirm the change was expected.")
}
