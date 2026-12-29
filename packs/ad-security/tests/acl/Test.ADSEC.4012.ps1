function Test-MtAdsecReanimateTombstones {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 holding the Reanimate-Tombstones right on the domain.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4012',
        Title        = 'Only Tier 0 principals should be able to restore deleted objects',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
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
    $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $context.DefaultNamingContext } catch { $null }
    if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain object could not be read.') }
    $rows = foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -RightParameters @{ Property = @(); ExtendedRight = @('Reanimate-Tombstones') }) {
        $kept = @($grant.Rights | Where-Object { $_ -in 'GenericAll', 'ControlAccess (all extended rights)', 'ControlAccess (Reanimate-Tombstones)' })
        if ($kept.Count -eq 0) { continue }
        $grant.Rights = $kept
        New-AdsecPrincipalRow -Grant $grant
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4012' -Rows $rows `
        -PassSummary 'Well done. Only Tier 0 principals can restore deleted objects in the domain.' `
        -FailSummary '{0} principal(s) outside Tier 0 can restore deleted objects in the domain.')
}
