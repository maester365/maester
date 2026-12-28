function Test-MtAdsecDefaultPolicyChange {
    <#
    .SYNOPSIS
    Checks whether the Default Domain Policy or Default Domain Controllers Policy was edited within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9009',
        Title        = 'Changes to the default domain and domain controller policies should be expected',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'Info',
        Mitre        = ('T1484.001'),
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
    $policies = [ordered]@{ '{31B2F340-016D-11D2-945F-00C04FB984F9}' = 'Default Domain Policy'; '{6AC1786C-016F-11D2-945F-00C04FB984F9}' = 'Default Domain Controllers Policy' }
    $read = 0
    $rows = foreach ($guid in $policies.Keys) {
        $dn = "CN=$guid,CN=Policies,CN=System,$($context.DefaultNamingContext)"
        $metadata = Get-AdsecAttributeMetadata -DistinguishedName $dn
        if ($null -eq $metadata) { continue }
        $read++
        $change = $metadata['versionnumber']
        if ($null -eq $change -or -not $change.Changed -or $change.Changed -lt $window.Since) { continue }
        [pscustomobject]@{ _Ids = @($dn, $guid, $policies[$guid]); GPO = $policies[$guid]; Edited = Format-AdsecDate -Date $change.Changed; 'Originating DC' = $change.OriginatingDc }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason 'Neither default policy could be read. They may have been deleted, which needs investigating too.') }
    return (Complete-AdsecCheck -TestId 'ADSEC.9009' -Rows $rows `
        -PassSummary "Well done. Neither default policy was edited in the last $($window.Days) days." `
        -FailSummary "{0} default policy(ies) were edited in the last $($window.Days) days. Confirm each change was expected.")
}
