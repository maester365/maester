function Test-MtAdsecCaSecurityExtensionDisabled {
    <#
    .SYNOPSIS
    Lists enterprise CAs that leave the SID security extension out of every certificate they issue.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5016',
        Title        = 'CAs should include the certificate security extension (ESC16)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads the CA servers over CIM, which needs Windows.'
        return $null
    }
    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    if ($pki.Cas.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5016' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        if (@($configuration.DisableExtensionList) -notcontains '1.3.6.1.4.1.311.25.2') { continue }
        [pscustomobject]@{
            _Ids    = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName)
            CA      = $ca.Name
            Server  = $ca.DnsHostName
            Setting = 'The security extension (1.3.6.1.4.1.311.25.2) is in DisableExtensionList'
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5016' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'No CA that could be read disables the security extension' `
        -PassSummary "Well done. None of the $($pki.Cas.Count) enterprise CA(s) disables the certificate security extension." `
        -FailSummary '{0} CA(s) leave the security extension out of every certificate, so certificates are mapped to accounts by name only and can be used to impersonate other accounts.')
}
