function Test-MtAdsecDcLegacyTls {
    <#
    .SYNOPSIS
    Lists domain controllers whose TLS server side (used by LDAPS and other services) accepts SSL 3.0, TLS 1.0 or TLS 1.1.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7033',
        Title        = 'Domain controllers should not accept SSL 3.0, TLS 1.0 or TLS 1.1',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1557', 'T1040'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:computer:ReadProperty', 'ActiveDirectory:Remote:Registry:Read'),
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
    # Without an explicit setting, SSL 3.0 is off from Windows Server 2016 (build 14393) and TLS 1.0 and 1.1
    # from Windows Server 2025 (build 26100).
    $protocols = [ordered]@{ 'SSL 3.0' = 14393; 'TLS 1.0' = 26100; 'TLS 1.1' = 26100 }
    $rows = foreach ($dc in $controllers) {
        $build = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key 'SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ValueName 'CurrentBuildNumber' -Type String
        $buildNumber = 0
        if ($build.Status -ne 'Read' -or -not [int]::TryParse([string]$build.Value, [ref]$buildNumber)) { $unchecked.Add("$($dc.dNSHostName): its Windows build could not be read ($($build.Error))"); continue }
        $accepted = [System.Collections.Generic.List[string]]::new()
        $failed = $null
        foreach ($protocol in $protocols.Keys) {
            $value = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key "SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\$protocol\Server" -ValueName 'Enabled' -Type DWord
            if ($value.Status -in 'Denied', 'Unreachable') { $failed = $value.Error; break }
            if ($value.Status -eq 'Read') {
                if ([long]$value.Value -ne 0) { $accepted.Add("$protocol (turned on)") }
            } elseif ($buildNumber -lt $protocols[$protocol]) {
                $accepted.Add("$protocol (Windows default)")
            }
        }
        if ($failed) { $unchecked.Add("$($dc.dNSHostName): $failed"); continue }
        if ($accepted.Count -eq 0) { continue }
        [pscustomobject]@{
            _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller' = $dc.dNSHostName
            'Windows build'     = $buildNumber
            Accepts             = $accepted -join ', '
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7033' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No domain controller that could be read accepts SSL 3.0, TLS 1.0 or TLS 1.1' `
        -PassSummary "Well done. None of the $($controllers.Count) domain controller(s) accepts SSL 3.0, TLS 1.0 or TLS 1.1." `
        -FailSummary '{0} domain controller(s) accept SSL 3.0, TLS 1.0 or TLS 1.1, protocol versions with known weaknesses that standards have retired.')
}
