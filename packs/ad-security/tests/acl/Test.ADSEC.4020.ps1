function Test-MtAdsecSiteTopologyControl {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that own or can change subnets, site links, site link bridges and the Sites, Subnets and Inter-Site Transports containers, or create sites and subnets.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4020',
        Title        = 'Only Tier 0 principals should control subnets, site links and the site containers',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $sites = "CN=Sites,$($context.ConfigurationNamingContext)"
    $filter = '(|(objectClass=sitesContainer)(objectClass=subnetContainer)(objectClass=subnet)(objectClass=interSiteTransportContainer)(objectClass=interSiteTransport)(objectClass=siteLink)(objectClass=siteLinkBridge))'
    try {
        $objects = @(Invoke-AdsecLdapSearch -BaseDN $sites -Filter $filter -Attributes 'name', 'objectClass', 'nTSecurityDescriptor' -SecurityDescriptor)
    } catch {
        return (Complete-AdsecInvestigate -Reason "The site topology could not be read: $($_.Exception.Message)")
    }
    # Site objects themselves are left to ADSEC.6004: every right that controls a site lets its holder link GPOs to it.
    $kinds = [ordered]@{ siteLinkBridge = 'Site link bridge'; siteLink = 'Site link'; subnet = 'Subnet'; interSiteTransport = 'Transport'; interSiteTransportContainer = 'Container'; subnetContainer = 'Container'; sitesContainer = 'Container' }
    $rights = @{ Property = @('siteObject', 'siteList', 'siteLinkList'); ExtendedRight = @(); ChildClass = @('site', 'subnet', 'siteLink', 'siteLinkBridge') }
    $holders = @{}
    $read = 0
    foreach ($object in $objects) {
        if ($null -eq $object.nTSecurityDescriptor) { continue }
        $read++
        $classes = @($object.objectClass)
        $kind = @($kinds.Keys | Where-Object { $classes -contains $_ })[0]
        $label = "$($kinds[$kind]) $($object.name)"
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$object.nTSecurityDescriptor)
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $rights) {
            $granted = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($granted.Count -eq 0) { continue }
            if (-not $holders.ContainsKey($grant.Sid)) {
                $holders[$grant.Sid] = [pscustomobject]@{
                    Objects = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    Rights  = [System.Collections.Generic.SortedSet[string]]::new()
                }
            }
            [void]$holders[$grant.Sid].Objects.Add($label)
            foreach ($right in $granted) { [void]$holders[$grant.Sid].Rights.Add($right) }
        }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the site topology objects could not be read.') }
    $rows = foreach ($sid in $holders.Keys) {
        [pscustomobject]@{
            _Ids      = @($sid, (Resolve-AdsecSid -Sid $sid))
            Principal = Get-AdsecPrincipalLabel -Sid $sid
            Objects   = $holders[$sid].Objects.Count
            Examples  = Format-AdsecList -Value @($holders[$sid].Objects) -Max 3
            Rights    = @($holders[$sid].Rights) -join ', '
        }
    }
    $note = if ($read -lt $objects.Count) { "The permissions of $($objects.Count - $read) of the $($objects.Count) site topology object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4020' -Rows $rows -Note $note `
        -PassSummary "Well done. Only Tier 0 principals control the $read subnet, site link and site container object(s)." `
        -FailSummary '{0} principal(s) outside Tier 0 control subnets, site links or the site containers.')
}
