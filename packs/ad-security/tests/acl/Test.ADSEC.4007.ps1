function Test-MtAdsecPrivilegedObjectControl {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 with control rights on Tier 0 groups, accounts and domain controllers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4007',
        Title        = 'Only Tier 0 principals should control privileged objects',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1556'),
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
    $objects = @(Get-AdsecTier0Object -Privileged $privileged)
    $unread = 0
    $rows = foreach ($object in $objects) {
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $object.DistinguishedName } catch { $null }
        if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { $unread++; continue }
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged) {
            New-AdsecPrincipalRow -Grant $grant -Id $object.DistinguishedName, $object.Name -Before ([ordered]@{ Object = $object.Name; Type = $object.ObjectClass })
        }
    }
    if ($objects.Count -gt 0 -and $unread -eq $objects.Count) { return (Complete-AdsecInvestigate -Reason 'The permissions of the Tier 0 objects could not be read.') }
    $note = if ($unread -gt 0) { "The permissions of $unread Tier 0 object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4007' -Rows $rows -Note $note `
        -PassSummary "Well done. Only Tier 0 principals have control rights on the $($objects.Count) Tier 0 objects." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 take control of Tier 0 objects.')
}
