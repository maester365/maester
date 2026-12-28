function Test-MtAdsecCaWebEnrollmentRelay {
    <#
    .SYNOPSIS
    Lists AD CS web enrollment pages and enrollment web services that accept HTTP or do not require extended protection for authentication.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5014',
        Title        = 'Certificate web enrollment should require HTTPS with extended protection (ESC8)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1557.001', 'T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:pKIEnrollmentService:ReadProperty', 'ActiveDirectory:Remote:Registry:Read', 'ActiveDirectory:Remote:AdminShare:Read'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5014' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest.' -FailSummary 'Not applicable.')
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $context = Get-AdsecLdapContext
    $services = @{}
    foreach ($entry in Invoke-AdsecLdapSearch -BaseDN "CN=Enrollment Services,CN=Public Key Services,CN=Services,$($context.ConfigurationNamingContext)" -Scope OneLevel -Filter '(objectClass=pKIEnrollmentService)' -Attributes 'cn', 'msPKI-Enrollment-Servers') {
        $services[[string]$entry.cn] = @(foreach ($value in @($entry.'msPKI-Enrollment-Servers')) { [regex]::Matches([string]$value, 'https?://\S+') | ForEach-Object { $_.Value } })
    }
    $rows = foreach ($ca in $pki.Cas) {
        $configuration = Get-AdsecCaConfiguration -Ca $ca
        if ($configuration.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($configuration.Error)"); continue }
        foreach ($url in @($services[$ca.Name])) {
            if ($url -notmatch '^http://') { continue }
            [pscustomobject]@{ _Ids = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName, $url); CA = $ca.Name; Endpoint = $url; Problem = 'Enrollment web service over HTTP' }
        }
        if (-not $configuration.SystemRoot) { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): the server's Windows folder could not be read."); continue }
        $web = Get-AdsecWebEnrollmentState -ComputerName $ca.DnsHostName -SystemRoot $configuration.SystemRoot
        if ($web.Status -ne 'Read') { $unchecked.Add("$($ca.Name) on $($ca.DnsHostName): $($web.Error)"); continue }
        if (-not $web.Installed) { continue }
        $problems = @(
            if (-not $web.RequireSsl) { 'Accepts HTTP' }
            if ($web.ExtendedProtection -ne 'Require') { "Extended protection is $($web.ExtendedProtection), not Require" }
        )
        if ($problems.Count -eq 0) { continue }
        [pscustomobject]@{ _Ids = @($ca.Name, $ca.DistinguishedName, $ca.DnsHostName, "$($ca.DnsHostName)/certsrv"); CA = $ca.Name; Endpoint = "http://$($ca.DnsHostName)/certsrv"; Problem = $problems -join '; ' }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.5014' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'CA(s)' `
        -NothingFound 'No web enrollment endpoint that could be read accepts relayed NTLM' `
        -PassSummary "Well done. No web enrollment endpoint of the $($pki.Cas.Count) enterprise CA(s) accepts HTTP or lacks extended protection." `
        -FailSummary '{0} AD CS web endpoint(s) accept NTLM over HTTP or without extended protection, so an attacker can relay a domain controller''s authentication to them and obtain its certificate.')
}
