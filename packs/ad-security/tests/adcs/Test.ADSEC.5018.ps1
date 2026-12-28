function Test-MtAdsecCaAuditFilter {
    <#
    .SYNOPSIS
    Lists enterprise CAs whose audit filter (AuditFilter) does not turn on all seven Certificate Services audit categories.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5018',
        Title        = 'CAs should audit every category of Certificate Services events',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'logging-and-detection',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1649', 'T1685.001'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5018' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        # AuditFilter bits, as on the Auditing tab of the CA's properties.
        $categories = @(
            @(1, 'Start and stop the CA service'), @(2, 'Back up and restore the CA database'), @(4, 'Issue and manage certificate requests')
            @(8, 'Revoke certificates and publish CRLs'), @(16, 'Change CA security settings'), @(32, 'Store and retrieve archived keys'), @(64, 'Change CA configuration')
        )
        $filter = if ($null -eq $configuration.AuditFilter) { 0 } else { [long]$configuration.AuditFilter }
        $missing = @($categories | Where-Object { ($filter -band $_[0]) -eq 0 } | ForEach-Object { $_[1] })
        if ($missing.Count -eq 0) { continue }
        [pscustomobject]@{
            _Ids        = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName)
            CA          = $ca.Name
            Server      = $ca.DnsHostName
            AuditFilter = if ($null -eq $configuration.AuditFilter) { 'Not set (0)' } else { "$filter" }
            'Not audited' = $missing -join '; '
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5018' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'Every CA that could be read audits all Certificate Services event categories' `
        -PassSummary "Well done. All $($pki.Cas.Count) enterprise CA(s) audit every category of Certificate Services events (AuditFilter 127)." `
        -FailSummary '{0} CA(s) do not audit every category of Certificate Services events, so certificate requests, issuance or changes to the CA may leave no record.')
}
