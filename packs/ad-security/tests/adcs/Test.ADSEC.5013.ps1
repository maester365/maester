function Test-MtAdsecCaManagementPermissions {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 with the Manage CA or Manage Certificates permission on an enterprise CA.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5013',
        Title        = 'Only Tier 0 principals should manage CAs or their certificates (ESC7)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:pKIEnrollmentService:ReadProperty', 'ActiveDirectory:Remote:Registry:Read'),
        Tag          = ('ADSEC', 'CertificateServices', 'Remote')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads the CA servers over CIM, which needs Windows.'
        return $null
    }
    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    if ($pki.Cas.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5013' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        if ($null -eq $configuration.Security) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the CA's permissions could not be read."); continue }
        $descriptor = try { [System.Security.AccessControl.RawSecurityDescriptor]::new([byte[]]$configuration.Security, 0) } catch { $null }
        if ($null -eq $descriptor -or $null -eq $descriptor.DiscretionaryAcl) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the CA's permissions could not be decoded."); continue }
        $found = [ordered]@{}
        foreach ($ace in $descriptor.DiscretionaryAcl) {
            if ([string]$ace.AceQualifier -ne 'AccessAllowed') { continue }
            $sid = $ace.SecurityIdentifier.Value
            if ($sid -eq 'S-1-5-18' -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee)) { continue }
            $rights = @(if ($ace.AccessMask -band 1) { 'Manage CA' }; if ($ace.AccessMask -band 2) { 'Manage certificates' })
            if ($rights.Count -eq 0) { continue }
            if (-not $found.Contains($sid)) { $found[$sid] = [System.Collections.Generic.List[string]]::new() }
            foreach ($right in $rights) { if (-not $found[$sid].Contains($right)) { $found[$sid].Add($right) } }
        }
        foreach ($sid in $found.Keys) {
            [pscustomobject]@{
                _Ids      = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName, $sid, (Resolve-AdsecSid -Sid $sid))
                CA        = $ca.Name
                Server    = $ca.DnsHostName
                Principal = Get-AdsecPrincipalLabel -Sid $sid
                Rights    = $found[$sid] -join ', '
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5013' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'No CA that could be read gives management rights outside Tier 0' `
        -PassSummary "Well done. Only Tier 0 principals can manage the $($pki.Cas.Count) enterprise CA(s) and their certificates." `
        -FailSummary '{0} principal(s) outside Tier 0 can manage a CA or approve its certificate requests, which leads to certificates for any account.')
}
