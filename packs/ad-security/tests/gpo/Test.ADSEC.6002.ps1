function Test-MtAdsecGpoEditPermissions {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can edit Group Policy objects in the directory.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6002',
        Title        = 'Only Tier 0 principals should be able to edit Group Policy objects',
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
    $policies = @(Invoke-AdsecLdapSearch -BaseDN "CN=Policies,CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=groupPolicyContainer)' -Attributes 'displayName', 'cn', 'nTSecurityDescriptor' -SecurityDescriptor)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy object could be read from the domain.') }
    $critical = Get-AdsecCriticalGpoLink
    $rights = @{ Property = @('gPCFileSysPath', 'gPCMachineExtensionNames', 'gPCUserExtensionNames', 'versionNumber'); ExtendedRight = @() }
    $unread = 0
    $onCritical = 0
    $rows = foreach ($gpo in $policies) {
        if ($null -eq $gpo.nTSecurityDescriptor) { $unread++; continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$gpo.nTSecurityDescriptor)
        $linked = $critical[([string]$gpo.cn).ToLowerInvariant()]
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -RightParameters $rights) {
            $grant.Rights = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($grant.Rights.Count -eq 0) { continue }
            if ($linked) { $onCritical++ }
            New-AdsecPrincipalRow -Grant $grant -Id $gpo.DistinguishedName, ([string]$gpo.cn), ([string]$gpo.displayName) -Before ([ordered]@{ GPO = $gpo.displayName; 'Linked to' = $linked })
        }
    }
    if ($unread -eq $policies.Count) { return (Complete-AdsecInvestigate -Reason 'The permissions of the Group Policy objects could not be read.') }
    $note = @(
        if ($onCritical -gt 0) { "$onCritical of them are on GPOs linked to the domain or the Domain Controllers OU, which apply to domain controllers or to every computer." }
        if ($unread -gt 0) { "The permissions of $unread GPO(s) could not be read." }
    ) -join ' '
    return (Complete-AdsecCheck -TestId 'ADSEC.6002' -Rows $rows -Note $note `
        -PassSummary "Well done. Only Tier 0 principals can edit the $($policies.Count) Group Policy objects." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 edit Group Policy objects.')
}
