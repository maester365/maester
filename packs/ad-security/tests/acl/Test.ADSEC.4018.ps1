function Test-MtAdsecOuAccidentalDeletion {
    <#
    .SYNOPSIS
    Lists organizational units without the deny-delete permission that protects them from accidental deletion.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4018',
        Title        = 'Organizational units should be protected from accidental deletion',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'infrastructure',
        ResourceType = 'OrganizationalUnit',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1485'),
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

    try {
        $units = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectClass=organizationalUnit)' -Attributes 'nTSecurityDescriptor', 'systemFlags' -SecurityDescriptor)
    } catch {
        return (Complete-AdsecInvestigate -Reason "Organizational units could not be read: $($_.Exception.Message)")
    }
    $unread = 0
    $system = 0
    $rows = foreach ($unit in $units) {
        # FLAG_DISALLOW_DELETE (0x80000000): Windows itself refuses to delete the OU, as with Domain Controllers.
        if ($unit.systemFlags -and (([int64]$unit.systemFlags -band 0x80000000) -ne 0)) { $system++; continue }
        if (-not $unit.nTSecurityDescriptor) { $unread++; continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$unit.nTSecurityDescriptor)
        # Protection is an explicit deny of Delete (0x10000) and Delete subtree (0x40) to Everyone.
        $protected = @($descriptor.Aces | Where-Object { $_.AceQualifier -eq 'AccessDenied' -and $_.Sid.Value -eq 'S-1-1-0' -and -not $_.IsInherited -and -not $_.InheritOnly -and (($_.AccessMask -band 0x10040) -eq 0x10040) }).Count -gt 0
        if (-not $protected) { [pscustomobject]@{ _Ids = @($unit.DistinguishedName); 'Organizational unit' = $unit.DistinguishedName } }
    }
    if ($units.Count -gt $system -and $unread -eq ($units.Count - $system)) { return (Complete-AdsecInvestigate -Reason 'The permissions of the organizational units could not be read.') }
    $note = if ($unread -gt 0) { "The permissions of $unread organizational unit(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4018' -Rows $rows -Note $note `
        -PassSummary "Well done. All $($units.Count) organizational unit(s) are protected from accidental deletion." `
        -FailSummary '{0} organizational unit(s) are not protected from accidental deletion.')
}
