function Test-MtAdsecSchemaPermissions {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 with control or create rights on the schema partition.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4010',
        Title        = 'Only Tier 0 principals should be able to change the schema',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1222.001'),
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
    $dn = $context.SchemaNamingContext
    $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $dn } catch { $null }
    if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { return (Complete-AdsecInvestigate -Reason "The permissions of the schema partition $dn could not be read.") }
    $rights = @{ Property = @(); ExtendedRight = @(); ChildClass = @('classSchema', 'attributeSchema') }
    $rows = foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $rights) { New-AdsecPrincipalRow -Grant $grant }
    return (Complete-AdsecCheck -TestId 'ADSEC.4010' -Rows $rows `
        -PassSummary 'Well done. Only Tier 0 principals can change the schema.' `
        -FailSummary '{0} principal(s) outside Tier 0 have control or create rights on the schema partition.')
}
