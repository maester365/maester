function Test-MtAdsecDefaultSecurityDescriptorChange {
    <#
    .SYNOPSIS
    Lists schema classes whose defaultSecurityDescriptor changed within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9005',
        Title        = 'Default permissions in the schema should not have changed recently',
        Product      = 'ad',
        Feature      = 'schema',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1222.001'),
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
    $filter = "(&(objectClass=classSchema)(whenChanged>=$(ConvertTo-AdsecGeneralizedTimeFilter -Date $window.Since)))"
    try {
        $classes = @(Invoke-AdsecLdapSearch -BaseDN $context.SchemaNamingContext -Scope OneLevel -Filter $filter -Attributes 'lDAPDisplayName')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'The schema could not be read.')
    }
    $unread = 0
    $rows = foreach ($class in $classes) {
        $metadata = Get-AdsecAttributeMetadata -DistinguishedName $class.DistinguishedName
        if ($null -eq $metadata) { $unread++; continue }
        $change = $metadata['defaultsecuritydescriptor']
        if ($null -eq $change -or -not $change.Changed -or $change.Changed -lt $window.Since -or $change.Version -le 1) { continue }
        [pscustomobject]@{ _Ids = @($class.DistinguishedName, [string]$class.lDAPDisplayName); Class = $class.lDAPDisplayName; Changed = Format-AdsecDate -Date $change.Changed; 'Changes so far' = $change.Version; 'Originating DC' = $change.OriginatingDc }
    }
    $note = if ($unread -gt 0) { "The replication metadata of $unread recently changed class(es) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.9005' -Rows $rows -Note $note `
        -PassSummary "Well done. No class's default permissions changed in the last $($window.Days) days." `
        -FailSummary "The default permissions of {0} schema class(es) changed in the last $($window.Days) days. Confirm each was expected.")
}
