function Test-MtAdsecCaSubjectAltNameFlag {
    <#
    .SYNOPSIS
    Lists enterprise CAs with the EDITF_ATTRIBUTESUBJECTALTNAME2 flag on.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5012',
        Title        = 'CAs should not accept subject alternative names from requesters (ESC6)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Critical',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5012' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        if ($null -eq $configuration.EditFlags) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the policy module's EditFlags could not be read."); continue }
        if (([long]$configuration.EditFlags -band 0x40000) -eq 0) { continue }
        [pscustomobject]@{
            _Ids    = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName)
            CA      = $ca.Name
            Server  = $ca.DnsHostName
            Setting = 'EDITF_ATTRIBUTESUBJECTALTNAME2 is on'
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5012' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'No CA that could be read accepts subject alternative names from requesters' `
        -PassSummary "Well done. None of the $($pki.Cas.Count) enterprise CA(s) accepts subject alternative names supplied in a request's attributes." `
        -FailSummary '{0} CA(s) accept a subject alternative name supplied by the requester for any template, so anyone who can enroll for an authentication certificate can request one for any user.')
}
