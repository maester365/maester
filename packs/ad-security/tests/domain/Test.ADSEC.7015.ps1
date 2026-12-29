function Test-MtAdsecDcLdapSigning {
    <#
    .SYNOPSIS
    Lists domain controllers that do not require LDAP signing.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7015',
        Title        = 'Domain controllers should require LDAP signing',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'authentication',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1557'),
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
    $meaning = @{ 0 = 'none'; 1 = 'negotiated, not required'; 2 = 'required' }
    $byDefault = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($dc in $controllers) {
        $value = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key 'SYSTEM\CurrentControlSet\Services\NTDS\Parameters' -ValueName 'LDAPServerIntegrity' -Type DWord
        if ($value.Status -in 'Denied', 'Unreachable') { $unchecked.Add("$($dc.dNSHostName): $($value.Error)"); continue }
        if ($value.Status -eq 'Read' -and [long]$value.Value -eq 2) { continue }
        # Windows Server 2025 (build 26100) and later require signing unless the separate enforcement policy is disabled.
        $build = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key 'SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ValueName 'CurrentBuildNumber' -Type String
        $buildNumber = 0
        if ($build.Status -ne 'Read' -or -not [int]::TryParse([string]$build.Value, [ref]$buildNumber)) { $unchecked.Add("$($dc.dNSHostName): its Windows build could not be read ($($build.Error))"); continue }
        if ($buildNumber -ge 26100) { $byDefault.Add([string]$dc.dNSHostName); continue }
        [pscustomobject]@{
            _Ids                  = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller'   = $dc.dNSHostName
            'Windows build'       = $buildNumber
            'LDAPServerIntegrity' = if ($value.Status -eq 'NotSet') { 'Not set' } else { "$($value.Value) ($($meaning[[int]$value.Value]))" }
        }
    }
    $note = if ($byDefault.Count -gt 0) { "$($byDefault.Count) domain controller(s) running Windows Server 2025 or later rely on its default enforcement of LDAP signing, which this check cannot read: $($byDefault -join ', '). Confirm that **Domain controller: LDAP server signing requirements Enforcement** is not set to Disabled, or set LDAPServerIntegrity to 2 to remove the doubt." }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7015' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' -Note $note `
        -NothingFound 'Every domain controller that could be read requires it' `
        -PassSummary "Well done. All $($controllers.Count) domain controller(s) require LDAP signing." `
        -FailSummary '{0} domain controller(s) do not require LDAP signing, so NTLM authentication can be relayed to their LDAP service.')
}
