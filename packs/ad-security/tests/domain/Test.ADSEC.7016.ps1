function Test-MtAdsecDcChannelBindingRequired {
    <#
    .SYNOPSIS
    Lists domain controllers that do not always require channel binding on LDAPS (LdapEnforceChannelBinding is not 2).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7016',
        Title        = 'Domain controllers should require LDAP channel binding',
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
    $meaning = @{ 0 = 'never'; 1 = 'when the client supports it'; 2 = 'always' }
    $rows = foreach ($dc in $controllers) {
        $value = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key 'SYSTEM\CurrentControlSet\Services\NTDS\Parameters' -ValueName 'LdapEnforceChannelBinding' -Type DWord
        if ($value.Status -in 'Denied', 'Unreachable') { $unchecked.Add("$($dc.dNSHostName): $($value.Error)"); continue }
        if ($value.Status -eq 'Read' -and [long]$value.Value -eq 2) { continue }
        $setting = if ($value.Status -eq 'NotSet') { 'Not set (the operating system default applies)' } else { "$($value.Value) ($($meaning[[int]$value.Value]))" }
        [pscustomobject]@{
            _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName)
            'Domain controller' = $dc.dNSHostName
            'LdapEnforceChannelBinding'         = $setting
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7016' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'Every domain controller that could be read requires it' `
        -PassSummary "Well done. All $($controllers.Count) domain controller(s) always require LDAP channel binding." `
        -FailSummary '{0} domain controller(s) do not always require channel binding, so NTLM authentication can be relayed to their LDAPS service.')
}
