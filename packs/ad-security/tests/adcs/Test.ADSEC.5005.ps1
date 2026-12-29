function Test-MtAdsecAdcsEsc5 {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can change the Public Key Services objects or take over the CA computer accounts.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5005',
        Title        = 'Only Tier 0 principals should control the AD CS configuration objects and CA servers (ESC5)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649', 'T1222.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'ADCS')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    if ($pki.Cas.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5005' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    $context = Get-AdsecLdapContext
    $expected = Get-AdsecPkiExpectedSid -State $pki
    $objects = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $pki.Base -Filter '(&(!(objectClass=pKICertificateTemplate))(!(objectClass=msPKI-Enterprise-Oid)))' -Attributes 'cn', 'objectClass', 'nTSecurityDescriptor' -SecurityDescriptor) {
        $objects.Add([pscustomobject]@{ Name = [string]$entry.cn; Type = [string]@($entry.objectClass)[-1]; DistinguishedName = $entry.DistinguishedName; Bytes = $entry.nTSecurityDescriptor; IsComputer = $false })
    }
    foreach ($ca in $pki.Cas | Where-Object DnsHostName) {
        $computer = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(&(objectCategory=computer)(dNSHostName=$($ca.DnsHostName)))" -Attributes 'sAMAccountName', 'nTSecurityDescriptor' -SecurityDescriptor | Select-Object -First 1
        if ($computer) { $objects.Add([pscustomobject]@{ Name = [string]$computer.sAMAccountName; Type = "CA server ($($ca.Name))"; DistinguishedName = $computer.DistinguishedName; Bytes = $computer.nTSecurityDescriptor; IsComputer = $true }) }
    }
    $pkiRights = @{ Property = @('cACertificate', 'certificateTemplates', 'dNSHostName'); ExtendedRight = @(); ChildClass = @('pKICertificateTemplate', 'msPKI-Enterprise-Oid', 'pKIEnrollmentService', 'certificationAuthority') }
    $rows = foreach ($object in $objects) {
        if ($null -eq $object.Bytes) { $unread++; continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$object.Bytes)
        $rights = if ($object.IsComputer) { @{} } else { $pkiRights }
        $ownExpected = if ($object.IsComputer) { @($expected | Where-Object { $_ -notlike '*-517' }) } else { $expected }
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -ExpectedSid $ownExpected -IncludeOwner -RightParameters $rights) {
            if (-not $object.IsComputer) { $grant.Rights = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' }) }
            if ($grant.Rights.Count -eq 0) { continue }
            New-AdsecPrincipalRow -Grant $grant -Id $object.DistinguishedName, $object.Name -Before ([ordered]@{ Object = $object.Name; Type = $object.Type })
        }
    }
    if ($objects.Count -gt 0 -and $unread -eq $objects.Count) { return (Complete-AdsecInvestigate -Reason 'The permissions of the AD CS objects could not be read.') }
    $note = if ($unread -gt 0) { "The permissions of $unread object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.5005' -Rows $rows -Note $note `
        -PassSummary "Well done. Only Tier 0 principals control the $($objects.Count) AD CS objects and CA servers." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 change AD CS configuration or take over a CA server.')
}
