function Test-MtAdsecDnsInsecureUpdate {
    <#
    .SYNOPSIS
    Lists DNS zones on domain controllers that accept nonsecure dynamic updates.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7019',
        Title        = 'DNS zones should accept only secure dynamic updates',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1557'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:computer:ReadProperty', 'ActiveDirectory:Remote:DnsServer:Read'),
        Tag          = ('ADSEC', 'Domain', 'Remote')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads the domain controllers over SMB and CIM, which needs Windows.'
        return $null
    }
    $controllers = @(Get-AdsecDomainController | Where-Object { $_.dNSHostName })
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller with a DNS host name could be read from the directory.') }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $servers = 0
    $zones = [ordered]@{}
    foreach ($dc in $controllers) {
        $state = Get-AdsecDnsServerZone -ComputerName $dc.dNSHostName
        if ($state.Status -eq 'NotDnsServer') { continue }
        if ($state.Status -ne 'Read') { $unchecked.Add("$($dc.dNSHostName): $($state.Error)"); continue }
        $servers++
        foreach ($zone in $state.Zones) {
            if ($zone.AutoCreated -or $zone.Name -eq 'TrustAnchors' -or -not ($zone.AllowUpdate -eq 1)) { continue }
            # An Active Directory-integrated zone is the same zone on every server: list it once.
            $key = if ($zone.DsIntegrated) { "ad|$($zone.Name)" } else { "$($dc.dNSHostName)|$($zone.Name)" }
            if (-not $zones.Contains($key)) { $zones[$key] = [pscustomobject]@{ Zone = $zone; Servers = [System.Collections.Generic.List[string]]::new() } }
            $zones[$key].Servers.Add([string]$dc.dNSHostName)
        }
    }
    $rows = foreach ($entry in $zones.Values) {
        [pscustomobject]@{
            _Ids               = @($entry.Zone.Name)
            Zone               = $entry.Zone.Name
            'AD-integrated'    = if ($entry.Zone.DsIntegrated) { 'Yes' } else { 'No' }
            'DNS server(s)'    = $entry.Servers -join ', '
            Setting            = 'Nonsecure and secure dynamic updates'
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7019' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No zone that could be read accepts nonsecure updates' `
        -PassSummary "Well done. No DNS zone accepts nonsecure dynamic updates on the $servers domain controller(s) that run DNS." `
        -FailSummary '{0} DNS zone(s) accept updates from anyone, without authentication, so any host can register or overwrite names in them.')
}
