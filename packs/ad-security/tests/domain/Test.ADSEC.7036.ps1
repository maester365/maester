function Test-MtAdsecDcLsaHardening {
    <#
    .SYNOPSIS
    Reads each domain controller's registry and lists LSA protection off, custom security packages allowed, DSRM network sign-in, LM or NTLMv1 accepted, LM hashes stored, anonymous users treated as Everyone, and blank passwords allowed over the network.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7036',
        Title        = 'Domain controllers should protect LSASS and refuse weak authentication in their effective settings',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'authentication',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003.001', 'T1547.005', 'T1557'),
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
    $lsa = 'SYSTEM\CurrentControlSet\Control\Lsa'
    # Each setting: where it is, what is expected, and when the value read (or its absence) is weak.
    $settings = @(
        [pscustomobject]@{ Key = $lsa; Name = 'RunAsPPL'; Expected = '1 (on, with UEFI lock) or 2 (on)'; Guidance = 'ISM-1861; CIS 18.9.27.2'
            Test = { param($status, $value) if ($status -eq 'NotSet') { 'Not set: LSA protection is off' } elseif ([long]$value -notin 1, 2) { "$value`: LSA protection is off" } } }
        [pscustomobject]@{ Key = 'SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'AllowCustomSSPsAPs'; Expected = '0'; Guidance = 'CIS 18.9.27.1'
            Test = { param($status, $value) if ($status -eq 'NotSet') { 'Not set: LSASS loads custom security packages' } elseif ([long]$value -ne 0) { "$value`: LSASS loads custom security packages" } } }
        [pscustomobject]@{ Key = $lsa; Name = 'DsrmAdminLogonBehavior'; Expected = '0 or not set'; Guidance = 'Windows default'
            Test = { param($status, $value) if ($status -eq 'Read' -and [long]$value -eq 2) { '2: the DSRM administrator can sign in at any time, also over the network' } } }
        [pscustomobject]@{ Key = $lsa; Name = 'LmCompatibilityLevel'; Expected = '5'; Guidance = 'ISM-1055; CIS 2.3.11.6'
            Test = { param($status, $value) if ($status -eq 'NotSet') { 'Not set (3): LM and NTLMv1 responses are accepted' } elseif ([long]$value -lt 5) { "$value`: LM or NTLMv1 responses are accepted" } } }
        [pscustomobject]@{ Key = $lsa; Name = 'NoLMHash'; Expected = '1 or not set'; Guidance = 'ISM-1055'
            Test = { param($status, $value) if ($status -eq 'Read' -and [long]$value -eq 0) { '0: LAN Manager hashes are stored at the next password change' } } }
        [pscustomobject]@{ Key = $lsa; Name = 'EveryoneIncludesAnonymous'; Expected = '0 or not set'; Guidance = 'CIS 2.3.10.5'
            Test = { param($status, $value) if ($status -eq 'Read' -and [long]$value -eq 1) { '1: anonymous users get every permission granted to Everyone' } } }
        [pscustomobject]@{ Key = $lsa; Name = 'LimitBlankPasswordUse'; Expected = '1 or not set'; Guidance = 'CIS 2.3.1.2'
            Test = { param($status, $value) if ($status -eq 'Read' -and [long]$value -eq 0) { '0: local accounts with a blank password can sign in over the network' } } }
    )
    $rows = foreach ($dc in $controllers) {
        $values = @{}
        foreach ($setting in $settings) { $values[$setting.Name] = Get-AdsecRemoteRegistryValue -ComputerName $dc.dNSHostName -Key $setting.Key -ValueName $setting.Name -Type DWord }
        $failed = @($values.Values | Where-Object { $_.Status -in 'Denied', 'Unreachable' })
        if ($failed.Count -gt 0) { $unchecked.Add("$($dc.dNSHostName): $($failed[0].Error)"); continue }
        foreach ($setting in $settings) {
            $problem = @($setting.Test.Invoke($values[$setting.Name].Status, $values[$setting.Name].Value))[0]
            if (-not $problem) { continue }
            [pscustomobject]@{
                _Ids                = @($dc.DistinguishedName, [string]$dc.dNSHostName, [string]$dc.sAMAccountName, $setting.Name)
                'Domain controller' = $dc.dNSHostName
                Setting             = $setting.Name
                Value               = $problem
                Expected            = $setting.Expected
                Guidance            = $setting.Guidance
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.7036' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'domain controller(s)' `
        -NothingFound 'No domain controller that could be read has weak LSA or authentication settings' `
        -PassSummary "Well done. All $($controllers.Count) domain controller(s) protect LSASS and refuse weak authentication." `
        -FailSummary '{0} setting(s) on domain controllers leave LSASS unprotected or accept weak authentication.')
}
