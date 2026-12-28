function Test-MtAdsecAdcsCaCertificateStrength {
    <#
    .SYNOPSIS
    Lists weak enterprise CA, NTAuth and Group Policy-deployed trusted certificates: small RSA keys or exponents, ROCA keys, DSA keys, or MD2, MD4, MD5, SHA-0 or SHA-1 signatures.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5011',
        Title        = 'CA certificates trusted in the forest should use strong keys and signatures',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:configuration:ReadProperty'),
        Tag          = ('ADSEC', 'ADCS', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    $certificates = @(
        foreach ($ca in $pki.Cas) { foreach ($bytes in $ca.Certificates) { [pscustomobject]@{ Source = "Enterprise CA $($ca.Name)"; Bytes = $bytes } } }
        foreach ($bytes in $pki.NtAuthCertificates) { [pscustomobject]@{ Source = 'NTAuth store'; Bytes = $bytes } }
    )
    # Trusted certificates deployed by Group Policy (Public Key Policies), in each GPO's Machine\Registry.pol.
    $unreadable = [System.Collections.Generic.List[string]]::new()
    foreach ($policy in @(Get-AdsecSysvolPolicy)) {
        if (-not $policy.Readable) { $unreadable.Add($policy.DisplayName); continue }
        $entries = try { @(Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Registry.pol' -Format RegistryPol) } catch { $unreadable.Add($policy.DisplayName); continue }
        foreach ($entry in $entries) {
            if ($null -eq $entry -or $entry.ValueName -ne 'Blob') { continue }
            if ($entry.Key -notmatch '^Software\\Policies\\Microsoft\\SystemCertificates\\([^\\]+)\\Certificates\\[^\\]+$') { continue }
            $store = $Matches[1]
            if ($store -notin 'Root', 'CA') { continue }
            $der = ConvertFrom-AdsecCertificateBlob -Blob ([byte[]]$entry.Value)
            if ($der) { $certificates += [pscustomobject]@{ Source = "GPO $($policy.DisplayName) ($store store)"; Bytes = $der } }
        }
    }
    $note = if ($unreadable.Count -gt 0) { "The SYSVOL files of these GPOs could not be read, so certificates they deploy were not checked: $($unreadable -join ', ')." }
    if ($certificates.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5011' -Rows @() -Note $note -PassSummary 'No enterprise CA is registered, the NTAuth store is empty and no GPO that was read deploys trusted certificates.' -FailSummary 'Not applicable.')
    }
    $rows = foreach ($item in $certificates) {
        $weak = @(Get-AdsecCertificateWeakness -Bytes ([byte[]]$item.Bytes))
        if ($weak.Count -eq 0) { continue }
        $subject = ''; $thumbprint = ''; $expires = $null
        try {
            $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]]$item.Bytes)
            $subject = $certificate.Subject; $thumbprint = $certificate.Thumbprint; $expires = $certificate.NotAfter
        } catch { $subject = 'Unreadable certificate' }
        [pscustomobject]@{ _Ids = @($subject, $thumbprint); Certificate = $subject; Source = $item.Source; Weakness = $weak -join ', '; Expires = Format-AdsecDate -Date $expires -Empty 'Unknown'; Thumbprint = $thumbprint }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.5011' -Rows $rows -Note $note `
        -PassSummary "Well done. The $($certificates.Count) enterprise CA, NTAuth and GPO-deployed certificate(s) use strong keys and signatures." `
        -FailSummary '{0} CA certificate(s) trusted in the forest use a weak key or signature algorithm.')
}
