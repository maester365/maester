function Test-MtAdsecDcNetlogonSecureChannel {
    <#
    .SYNOPSIS
    Lists domain controllers that exempt accounts from secure Netlogon RPC, or have its enforcement turned off.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7017',
        Title        = 'Domain controllers should not allow vulnerable Netlogon secure channels (Zerologon)',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'authentication',
        ResourceType = 'DomainController',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1210'),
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
    $key = 'SYSTEM\CurrentControlSet\Services\Netlogon\Parameters'
    $rows = foreach ($dc in $controllers) {
        $enforcement = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key $key -ValueName 'FullSecureChannelProtection' -Type DWord
        $allowList = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key $key -ValueName 'VulnerableChannelAllowList' -Type String
        $failed = @($enforcement, $allowList | Where-Object { $_.Status -in 'Denied', 'Unreachable' })
        if ($failed.Count -gt 0) { $unchecked.Add("$($dc.dNSHostName): $($failed[0].Error)"); continue }
        $ids = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
        if ($enforcement.Status -eq 'Read' -and [long]$enforcement.Value -eq 0) {
            [pscustomobject]@{ _Ids = $ids; 'Domain controller' = $dc.dNSHostName; Setting = 'FullSecureChannelProtection = 0'; Exempted = '' }
        }
        if ($allowList.Status -eq 'Read' -and $allowList.Value) {
            $exempted = try {
                $descriptor = [System.Security.AccessControl.RawSecurityDescriptor]::new((@($allowList.Value) -join ''))
                @($descriptor.DiscretionaryAcl | Where-Object { [string]$_.AceQualifier -eq 'AccessAllowed' } | ForEach-Object { Get-AdsecPrincipalLabel -Sid $_.SecurityIdentifier.Value }) -join ', '
            } catch { (@($allowList.Value) -join '') }
            [pscustomobject]@{ _Ids = $ids; 'Domain controller' = $dc.dNSHostName; Setting = 'VulnerableChannelAllowList is set'; Exempted = $exempted }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7017' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No domain controller that could be read allows vulnerable Netlogon secure channels' `
        -PassSummary "Well done. None of the $($controllers.Count) domain controller(s) allows vulnerable Netlogon secure channel connections." `
        -FailSummary '{0} setting(s) let accounts use vulnerable Netlogon secure channels, which an attacker can use to take over a domain controller (Zerologon).')
}
