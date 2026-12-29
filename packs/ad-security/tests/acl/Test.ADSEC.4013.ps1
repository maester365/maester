function Test-MtAdsecBadSuccessorDmsa {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can create dMSAs in an OU or container (BadSuccessor).
    #>
    [MaesterTest(
        Id           = 'ADSEC.4013',
        Title        = 'Principals outside Tier 0 should not be able to create delegated managed service accounts',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1078.002'),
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
    if ($null -eq (Get-AdsecWellKnownGuid -Name 'msDS-DelegatedManagedServiceAccount')) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4013' -Rows @() -PassSummary 'The schema has no delegated managed service account class (it arrives with Windows Server 2025), so dMSAs cannot be created.' -FailSummary 'Not applicable.')
    }
    $containers = @(Get-AdsecOrganizationalContainer)
    if ($containers.Count -eq 0 -or @($containers | Where-Object Descriptor).Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain root and OUs could not be read.') }
    $rights = @{ Property = @(); ExtendedRight = @(); ChildClass = @('msDS-DelegatedManagedServiceAccount'); IncludeAll = $false }
    $classes = 'organizationalUnit', 'container', 'domainDNS'
    $rows = foreach ($container in $containers | Where-Object { $_.Descriptor }) {
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $container.Descriptor -Privileged $privileged -ExplicitOnly -IncludeInheritOnly -IncludeOwner -RightParameters $rights -AppliesToClass $classes) {
            New-AdsecPrincipalRow -Grant $grant -Id $container.DistinguishedName -AppliesTo -Before ([ordered]@{ Container = $container.DistinguishedName })
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4013' -Rows $rows `
        -PassSummary 'Well done. No principal outside Tier 0 can create delegated managed service accounts.' `
        -FailSummary '{0} permission(s) let principals outside Tier 0 create delegated managed service accounts, which can be used to take over any account, including Domain Admins (BadSuccessor).')
}
