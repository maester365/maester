function Test-MtAdsecCaRpcEncryption {
    <#
    .SYNOPSIS
    Lists enterprise CAs that accept certificate requests over RPC without packet privacy.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5015',
        Title        = 'CAs should require encrypted certificate requests over RPC (ESC11)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1557.001', 'T1649'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5015' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        if ($null -eq $configuration.InterfaceFlags) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): InterfaceFlags is not set."); continue }
        if (([long]$configuration.InterfaceFlags -band 0x200) -ne 0) { continue }
        [pscustomobject]@{
            _Ids    = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName)
            CA      = $ca.Name
            Server  = $ca.DnsHostName
            Setting = 'IF_ENFORCEENCRYPTICERTREQUEST is off'
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5015' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'No CA that could be read accepts unencrypted RPC requests' `
        -PassSummary "Well done. All $($pki.Cas.Count) enterprise CA(s) require encrypted certificate requests over RPC." `
        -FailSummary '{0} CA(s) accept certificate requests over RPC without encryption, so relayed NTLM authentication can be used to request certificates.')
}
