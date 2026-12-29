function Test-MtAdsecGpoLinkPermissions {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can link Group Policy objects at the domain, Domain Controllers OU or site level.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6004',
        Title        = 'Only Tier 0 principals should be able to link GPOs to the domain, the Domain Controllers OU or sites',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'GroupPolicy')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $root = $context.DefaultNamingContext
    $targets = @(
        [pscustomobject]@{ Scope = 'Domain'; DistinguishedName = $root }
        [pscustomobject]@{ Scope = 'Domain Controllers OU'; DistinguishedName = "OU=Domain Controllers,$root" }
        foreach ($site in Invoke-AdsecLdapSearch -BaseDN "CN=Sites,$($context.ConfigurationNamingContext)" -Scope OneLevel -Filter '(objectClass=site)' -Attributes 'cn') {
            [pscustomobject]@{ Scope = "Site $($site.cn)"; DistinguishedName = $site.DistinguishedName }
        }
    )
    $rights = @{ Property = @('gPLink', 'gPOptions'); ExtendedRight = @() }
    $read = 0
    $rows = foreach ($target in $targets) {
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $target.DistinguishedName } catch { $null }
        if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { continue }
        $read++
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $rights) {
            $grant.Rights = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($grant.Rights.Count -eq 0) { continue }
            New-AdsecPrincipalRow -Grant $grant -Id $target.DistinguishedName -Before ([ordered]@{ Scope = $target.Scope })
        }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain, the Domain Controllers OU and the sites could not be read.') }
    $note = if ($read -lt $targets.Count) { "The permissions of $($targets.Count - $read) of the $($targets.Count) containers could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.6004' -Rows $rows -Note $note -NoSort `
        -PassSummary "Well done. Only Tier 0 principals can link GPOs to the domain, the Domain Controllers OU and the $($targets.Count - 2) site(s)." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 link GPOs where they apply to domain controllers or to every computer in the domain or a site.')
}
