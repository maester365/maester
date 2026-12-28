function Test-MtAdsecAdminSdHolderPermissions {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 with control rights on AdminSDHolder.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4002',
        Title        = 'Only Tier 0 principals should control the AdminSDHolder object',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1222.001'),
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
    $dn = "CN=AdminSDHolder,CN=System,$($context.DefaultNamingContext)"
    $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $dn } catch { $null }
    if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { return (Complete-AdsecInvestigate -Reason "The permissions of $dn could not be read.") }
    $rows = foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner) { New-AdsecPrincipalRow -Grant $grant }
    return (Complete-AdsecCheck -TestId 'ADSEC.4002' -Rows $rows `
        -PassSummary 'Well done. Only Tier 0 principals can change the AdminSDHolder object.' `
        -FailSummary '{0} principal(s) outside Tier 0 can change the AdminSDHolder object, and through it every privileged account and group.')
}
