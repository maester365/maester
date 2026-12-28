function Test-MtAdsecDcNtlmAudit {
    <#
    .SYNOPSIS
    Reads each domain controller's registry and lists those that do not audit all NTLM authentication in the domain, incoming NTLM traffic and outgoing NTLM traffic, as the CIS benchmark and Microsoft Defender for Identity require, with whether NTLM is restricted.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7037',
        Title        = 'Domain controllers should audit NTLM authentication so that NTLM can be restricted',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'logging-and-detection',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1550.002', 'T1557'),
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
    $netlogon = 'SYSTEM\CurrentControlSet\Services\Netlogon\Parameters'
    $msv = 'SYSTEM\CurrentControlSet\Control\Lsa\MSV1_0'
    # Each audit setting: where it is, its meaning per value, and the test for a value that is too weak. A
    # value that is not set counts as 0 (the Windows default: off).
    $settings = @(
        [pscustomobject]@{ Key = $netlogon; Name = 'AuditNTLMInDomain'; Required = '7 (enable all)'; Source = 'CIS 2.3.11.12; MDI'
            Names = @{ 0 = 'off'; 1 = 'domain accounts to domain servers only'; 3 = 'domain accounts only'; 5 = 'domain servers only'; 7 = 'enable all' }; Ok = { param($v) $v -eq 7 } }
        [pscustomobject]@{ Key = $msv; Name = 'AuditReceivingNTLMTraffic'; Required = '2 (all accounts)'; Source = 'CIS 2.3.11.11; MDI'
            Names = @{ 0 = 'off'; 1 = 'domain accounts only'; 2 = 'all accounts' }; Ok = { param($v) $v -eq 2 } }
        [pscustomobject]@{ Key = $msv; Name = 'RestrictSendingNTLMTraffic'; Required = '1 (audit all) or 2 (deny all)'; Source = 'CIS 2.3.11.13; MDI'
            Names = @{ 0 = 'allow all, not audited'; 1 = 'audit all'; 2 = 'deny all' }; Ok = { param($v) $v -in 1, 2 } }
    )
    $restrictNames = @{ 0 = 'Not restricted'; 1 = 'Denied for domain accounts to domain servers'; 3 = 'Denied for domain accounts'; 5 = 'Denied to domain servers'; 7 = 'Denied for all' }
    $rows = foreach ($dc in $controllers) {
        $values = @{}
        foreach ($setting in $settings) { $values[$setting.Name] = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key $setting.Key -ValueName $setting.Name -Type DWord }
        $restrict = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key $netlogon -ValueName 'RestrictNTLMInDomain' -Type DWord
        $failed = @(@($values.Values) + $restrict | Where-Object { $_.Status -in 'Denied', 'Unreachable' })
        if ($failed.Count -gt 0) { $unchecked.Add("$($dc.dNSHostName): $($failed[0].Error)"); continue }
        $restrictValue = if ($restrict.Status -eq 'Read') { [long]$restrict.Value } else { 0 }
        $restriction = if ($restrictNames.ContainsKey([int]$restrictValue)) { "$($restrictNames[[int]$restrictValue]) ($restrictValue)" } else { "$restrictValue" }
        foreach ($setting in $settings) {
            $read = $values[$setting.Name]
            $value = if ($read.Status -eq 'Read') { [long]$read.Value } else { 0 }
            if (@($setting.Ok.Invoke($value))[0]) { continue }
            $meaning = if ($setting.Names.ContainsKey([int]$value)) { $setting.Names[[int]$value] } else { 'unknown' }
            [pscustomobject]@{
                _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName, $setting.Name)
                'Domain controller' = $dc.dNSHostName
                Setting             = $setting.Name
                Value               = if ($read.Status -eq 'Read') { "$value ($meaning)" } else { "Not set ($meaning)" }
                Required            = $setting.Required
                Source              = $setting.Source
                'NTLM restriction'  = $restriction
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7037' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'Every domain controller that could be read audits NTLM authentication and traffic' `
        -PassSummary "Well done. All $($controllers.Count) domain controller(s) audit all NTLM authentication in the domain and all incoming and outgoing NTLM traffic." `
        -FailSummary '{0} NTLM audit setting(s) on domain controllers are off or partial, so the accounts and servers that still use NTLM cannot be found before it is restricted.')
}
