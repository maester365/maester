function Test-MtAdsecInstallReplicaRight {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 holding the Add/Remove Replica In Domain right on the domain.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4015',
        Title        = 'Only Tier 0 principals should be able to add domain controllers',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1207'),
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
    $rows = foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -RightParameters @{ Property = @(); ExtendedRight = @('DS-Install-Replica') }) {
        $kept = @($grant.Rights | Where-Object { $_ -in 'GenericAll', 'ControlAccess (all extended rights)', 'ControlAccess (DS-Install-Replica)' })
        if ($kept.Count -eq 0) { continue }
        $grant.Rights = $kept
        New-AdsecPrincipalRow -Grant $grant
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4015' -Rows $rows `
        -PassSummary 'Well done. Only Tier 0 principals can add domain controllers to the domain.' `
        -FailSummary '{0} principal(s) outside Tier 0 hold the right to add domain controllers to the domain.')
}
