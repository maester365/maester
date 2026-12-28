function Test-MtAdsecDnsZoneTransfer {
    <#
    .SYNOPSIS
    Lists DNS zones on domain controllers that allow zone transfers to any server.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7018',
        Title        = 'DNS zones should not be transferable to any server',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1590.002'),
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
            if ($zone.AutoCreated -or $zone.Name -eq 'TrustAnchors' -or -not ($zone.SecureSecondaries -eq 0 -and $zone.ZoneType -in 1, 2)) { continue }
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
            Setting            = 'Zone transfers to any server'
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7018' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No zone that could be read allows transfers to any server' `
        -PassSummary "Well done. No DNS zone allows transfers to any server on the $servers domain controller(s) that run DNS." `
        -FailSummary '{0} DNS zone(s) can be copied in full by any host that asks, which maps the network for an attacker.')
}
