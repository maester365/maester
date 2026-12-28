function Test-MtAdsecRiskyDelegatedPermission {
    <#
    .SYNOPSIS
    Lists permissions set on the domain root, OUs and default containers that let principals outside Tier 0 take over the objects below.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4009',
        Title        = 'Delegated permissions on the domain and its OUs should not allow account takeover',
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
    $containers = @(Get-AdsecOrganizationalContainer)
    if ($containers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No OU or container could be read.') }
    $unread = @($containers | Where-Object { $null -eq $_.Descriptor })
    if ($unread.Count -eq $containers.Count) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain root and OUs could not be read.') }
    $rows = foreach ($container in $containers | Where-Object { $_.Descriptor }) {
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $container.Descriptor -Privileged $privileged -ExplicitOnly -IncludeInheritOnly) {
            New-AdsecPrincipalRow -Grant $grant -Id $container.DistinguishedName -AppliesTo -Before ([ordered]@{ Container = $container.DistinguishedName })
        }
    }
    $note = if ($unread.Count -gt 0) { "The permissions of $($unread.Count) container(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4009' -Rows $rows -Note $note `
        -PassSummary "Well done. No permission set on the domain root, $($containers.Count - 1) OU(s) and default containers lets a principal outside Tier 0 take over accounts." `
        -FailSummary '{0} delegated permission(s) let principals outside Tier 0 take over the objects they apply to. Confirm each is intended.')
}
