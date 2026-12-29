function Test-MtAdsecDcWebClientService {
    <#
    .SYNOPSIS
    Lists domain controllers where the WebClient (WebDAV) service is running or can be started.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7032',
        Title        = 'Domain controllers should not run the WebClient service',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1187'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:computer:ReadProperty', 'ActiveDirectory:Remote:Cim:Win32_Service:Read'),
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
        $service = Get-AdsecRemoteService -ComputerName $dc.dNSHostName -Name 'WebClient'
        if ($service.Status -eq 'NotInstalled') { continue }
        if ($service.Status -ne 'Read') { $unchecked.Add("$($dc.dNSHostName): $($service.Error)"); continue }
        if ($service.State -ne 'Running' -and $service.StartMode -eq 'Disabled') { continue }
        [pscustomobject]@{
            _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller' = $dc.dNSHostName
            'Read-only'         = if ($dc.IsReadOnly) { 'Yes' } else { 'No' }
            WebClient           = if ($service.State -eq 'Running') { "Running (start mode $($service.StartMode))" } else { "$($service.State), start mode $($service.StartMode): can be started" }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7032' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No domain controller that could be read has the WebClient service available' `
        -PassSummary "Well done. The WebClient service is not installed, or is disabled, on all $($controllers.Count) domain controller(s)." `
        -FailSummary '{0} domain controller(s) have the WebClient service available, which lets an attacker make them authenticate over HTTP, where NTLM can be relayed to LDAP.')
}
