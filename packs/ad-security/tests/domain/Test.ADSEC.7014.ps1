function Test-MtAdsecDcSpoolerService {
    <#
    .SYNOPSIS
    Lists domain controllers that run the Print Spooler.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7014',
        Title        = 'Domain controllers should not run the Print Spooler',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1187', 'T1557.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:computer:ReadProperty', 'ActiveDirectory:Remote:Cim:Win32_Service:Read', 'ActiveDirectory:Remote:NamedPipe:Connect'),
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
    $rows = foreach ($dc in $controllers) {
        # The service state is the answer. Remote printing may use RPC over TCP rather than the named pipe, so
        # a missing pipe does not show that the spooler is off: only an open pipe counts without the state.
        $service = Get-AdsecRemoteService -ComputerName $dc.dNSHostName -Name 'Spooler'
        $finding = $null
        if ($service.Status -eq 'Read') {
            if ($service.State -ne 'Running') { continue }
            $finding = "Running (start mode $($service.StartMode))"
        } elseif ($service.Status -eq 'NotInstalled') {
            continue
        } else {
            $probe = Test-AdsecNamedPipe -ComputerName $dc.dNSHostName -Name 'spoolss'
            if ($probe.Status -ne 'Open') { $unchecked.Add("$($dc.dNSHostName): the service state could not be read ($($service.Error))"); continue }
            $finding = 'Answers on \pipe\spoolss (the service state could not be read)'
        }
        [pscustomobject]@{
            _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller' = $dc.dNSHostName
            'Read-only'         = if ($dc.IsReadOnly) { 'Yes' } else { 'No' }
            'Print Spooler'     = $finding
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7014' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No domain controller that could be reached runs the Print Spooler' `
        -PassSummary "Well done. The Print Spooler is not running on any of the $($controllers.Count) domain controller(s)." `
        -FailSummary '{0} domain controller(s) run the Print Spooler, which anyone in the domain can use to make them authenticate to a server of their choosing.')
}
