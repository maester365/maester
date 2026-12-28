function Test-MtAdsecDcUptimeAndUpdate {
    <#
    .SYNOPSIS
    Lists domain controllers not restarted for more than 180 days, or whose newest installed update is more than 60 days old.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7034',
        Title        = 'Domain controllers should be restarted and updated regularly',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1210'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:computer:ReadProperty', 'ActiveDirectory:Remote:Cim:Win32_OperatingSystem:Read', 'ActiveDirectory:Remote:Cim:Win32_QuickFixEngineering:Read'),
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
    $maxUptime = 180
    $maxUpdateAge = 60
    $rows = foreach ($dc in $controllers) {
        $os = Get-AdsecRemoteCimInstance -ComputerName $dc.dNSHostName -ClassName 'Win32_OperatingSystem' -Property 'LastBootUpTime'
        if ($os.Status -ne 'Read' -or $os.Instances.Count -eq 0) { $unchecked.Add("$($dc.dNSHostName): $($os.Error)"); continue }
        $boot = $os.Instances[0].LastBootUpTime -as [datetime]
        $updates = Get-AdsecRemoteCimInstance -ComputerName $dc.dNSHostName -ClassName 'Win32_QuickFixEngineering' -Property 'HotFixID', 'InstalledOn'
        $newest = $null
        if ($updates.Status -eq 'Read') {
            $newest = @($updates.Instances | ForEach-Object { $_.InstalledOn -as [datetime] } | Where-Object { $_ } | Sort-Object -Descending | Select-Object -First 1)[0]
        }
        $problems = @(
            if ($boot -and (Get-AdsecAgeDays -Date $boot) -gt $maxUptime) { "Not restarted for $(Get-AdsecAgeDays -Date $boot) days" }
            if ($updates.Status -ne 'Read') { "Installed updates could not be read ($($updates.Error))" }
            elseif ($null -eq $newest) { 'No installed update with a date was found' }
            elseif ((Get-AdsecAgeDays -Date $newest) -gt $maxUpdateAge) { "Newest update installed $(Get-AdsecAgeDays -Date $newest) days ago" }
        )
        if ($problems.Count -eq 0) { continue }
        [pscustomobject]@{
            _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller' = $dc.dNSHostName
            'Last restart'      = Format-AdsecDate -Date $boot -Empty 'Unknown'
            'Newest update'     = Format-AdsecDate -Date $newest -Empty 'Unknown'
            Problem             = $problems -join '; '
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7034' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'Every domain controller that could be read was restarted and updated recently' `
        -PassSummary "Well done. All $($controllers.Count) domain controller(s) were restarted in the last 180 days and have an update installed in the last 60 days." `
        -FailSummary '{0} domain controller(s) have not been restarted or updated recently, so security updates are probably missing or not yet in effect.')
}
