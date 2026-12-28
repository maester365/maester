function Test-MtAdsecPrivilegedObjectOwner {
    <#
    .SYNOPSIS
    Lists Tier 0 groups, accounts and domain controllers whose owner is outside Tier 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4006',
        Title        = 'Privileged objects should be owned by Tier 0 principals',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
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
    $objects = @(Get-AdsecTier0Object -Privileged $privileged)
    $unread = 0
    $rows = foreach ($object in $objects) {
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $object.DistinguishedName } catch { $null }
        if ($null -eq $descriptor -or $null -eq $descriptor.Owner) { $unread++; continue }
        $owner = $descriptor.Owner.ToString()
        if (Test-AdsecPrivilegedSid -Sid $owner -Privileged $privileged -AsTrustee) { continue }
        [pscustomobject]@{
            _Ids                 = @($object.DistinguishedName, $object.Sid, $object.Name, $owner)
            Object               = $object.Name
            Type                 = $object.ObjectClass
            Owner                = Get-AdsecPrincipalLabel -Sid $owner
            'Distinguished name' = $object.DistinguishedName
        }
    }
    if ($objects.Count -gt 0 -and $unread -eq $objects.Count) { return (Complete-AdsecInvestigate -Reason 'The owners of the Tier 0 objects could not be read.') }
    $note = if ($unread -gt 0) { "The owner of $unread Tier 0 object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4006' -Rows $rows -Note $note `
        -PassSummary "Well done. All $($objects.Count) Tier 0 objects are owned by Tier 0 principals." `
        -FailSummary '{0} Tier 0 object(s) are owned by a principal outside Tier 0, which can change their permissions at any time.')
}
