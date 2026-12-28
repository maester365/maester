function Test-MtAdsecGpoWeakSecurityOption {
    <#
    .SYNOPSIS
    Lists Group Policy objects that set security options to values weaker than the CIS benchmark: blank passwords over the network, LDAP client signing or sealing off, machine password changes stopped, LM or NTLMv1 allowed, anonymous access widened, and weakened hardened UNC paths.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6017',
        Title        = 'Group Policy should not weaken authentication and anonymous access settings',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'authentication',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1557', 'T1078.003'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy objects could be read from the domain, so this could not be checked.') }
    $critical = Get-AdsecCriticalGpoLink
    $unreadable = [System.Collections.Generic.List[object]]::new()
    # Security options in GptTmpl.inf: [Registry Values] "<key>=<type>,<data>". Test gets the value and the
    # GPO's scope (whether it is linked where it applies to domain controllers) and returns why it is weak.
    $options = @(
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\LimitBlankPasswordUse'; Name = 'Accounts: Limit local account use of blank passwords to console logon only'; Cis = '2.3.1.2'
            Test = { param($v, $dc) if ($v -eq '0') { 'Disabled: local accounts with a blank password can sign in over the network' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\SubmitControl'; Name = 'Domain controller: Allow server operators to schedule tasks'; Cis = '2.3.5.1'
            Test = { param($v, $dc) if ($dc -and $v -eq '1') { 'Enabled on domain controllers: Server Operators can run tasks as SYSTEM' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\RefusePasswordChange'; Name = 'Domain controller: Refuse machine account password changes'; Cis = '2.3.5.5'
            Test = { param($v, $dc) if ($dc -and $v -eq '1') { 'Enabled on domain controllers: computer passwords never change' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\DisablePasswordChange'; Name = 'Domain member: Disable machine account password changes'; Cis = '2.3.6.4'
            Test = { param($v, $dc) if ($v -eq '1') { 'Enabled: computer passwords never change' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\MaximumPasswordAge'; Name = 'Domain member: Maximum machine account password age'; Cis = '2.3.6.5'
            Test = { param($v, $dc) $n = $v -as [int]; if ($null -ne $n -and ($n -eq 0 -or $n -gt 30)) { "$n days (CIS: 30 or fewer, but not 0)" } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\LmCompatibilityLevel'; Name = 'Network security: LAN Manager authentication level'; Cis = '2.3.11.6'
            Test = { param($v, $dc) $n = $v -as [int]
                if ($null -eq $n) { return }
                if ($n -lt 3) { "$n`: computers send LM or NTLMv1 responses" }
                elseif ($dc -and $n -lt 5) { "$n on domain controllers: they still accept LM or NTLMv1 responses" } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\LDAP\LDAPClientIntegrity'; Name = 'Network security: LDAP client signing requirements'; Cis = '2.3.11.8'
            Test = { param($v, $dc) if ($v -eq '0') { 'None: LDAP requests are not signed' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\LDAP\LDAPClientConfidentiality'; Name = 'Network security: LDAP client encryption requirements'; Cis = '2.3.11.7'
            Test = { param($v, $dc) if ($v -eq '0') { 'None: LDAP traffic is not sealed' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\RestrictAnonymousSAM'; Name = 'Network access: Do not allow anonymous enumeration of SAM accounts'; Cis = '2.3.10.2'
            Test = { param($v, $dc) if ($v -eq '0') { 'Disabled: anonymous users can list accounts' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\EveryoneIncludesAnonymous'; Name = 'Network access: Let Everyone permissions apply to anonymous users'; Cis = '2.3.10.5'
            Test = { param($v, $dc) if ($v -eq '1') { 'Enabled: anonymous users get everything granted to Everyone' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\LanManServer\Parameters\RestrictNullSessAccess'; Name = 'Network access: Restrict anonymous access to Named Pipes and Shares'; Cis = '2.3.10.10'
            Test = { param($v, $dc) if ($v -eq '0') { 'Disabled: anonymous users can reach named pipes and shares' } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Services\LanManServer\Parameters\NullSessionShares'; Name = 'Network access: Shares that can be accessed anonymously'; Cis = '2.3.10.12'
            Test = { param($v, $dc) $shares = @(([string]$v -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }); if ($shares.Count -gt 0) { "Anonymous access to: $($shares -join ', ')" } } }
        @{ Key = 'MACHINE\System\CurrentControlSet\Control\Lsa\MSV1_0\allownullsessionfallback'; Name = 'Network security: Allow LocalSystem NULL session fallback'; Cis = '2.3.11.2'
            Test = { param($v, $dc) if ($v -eq '1') { 'Enabled: services running as SYSTEM can fall back to anonymous sessions' } } }
        @{ Key = 'MACHINE\Software\Microsoft\Windows NT\CurrentVersion\Setup\RecoveryConsole\SecurityLevel'; Name = 'Recovery console: Allow automatic administrative logon'; Cis = $null
            Test = { param($v, $dc) if ($v -eq '1') { 'Enabled: the recovery console opens without a password' } } }
    )
    $hardenedKey = 'Software\Policies\Microsoft\Windows\NetworkProvider\HardenedPaths'
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        $linked = $critical[$policy.Guid.ToLowerInvariant()]
        $found = [System.Collections.Generic.List[object]]::new()
        try {
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
            if ($ini -and $ini['Registry Values']) {
                foreach ($option in $options) {
                    if (-not $ini['Registry Values'].ContainsKey($option.Key)) { continue }
                    $value = (([string]$ini['Registry Values'][$option.Key]) -split ',', 2)[-1].Trim().Trim('"')
                    $problem = @($option.Test.Invoke($value, [bool]$linked))[0]
                    if ($problem) { $found.Add([pscustomobject]@{ Setting = $option.Name; Value = $problem; Cis = $option.Cis }) }
                }
            }
            if ($ini -and $ini['System Access'] -and [string]$ini['System Access']['LSAAnonymousNameLookup'] -eq '1') {
                $found.Add([pscustomobject]@{ Setting = 'Network access: Allow anonymous SID/Name translation'; Value = 'Enabled: anonymous users can look up account names'; Cis = '2.3.10.1' })
            }
            # Hardened UNC paths: a rule for NETLOGON or SYSVOL that turns off mutual authentication or integrity.
            foreach ($entry in @(Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Registry.pol' -Format RegistryPol)) {
                if ($null -eq $entry -or $entry.Key.Trim('\') -ne $hardenedKey -or $entry.ValueName -notmatch '\\(NETLOGON|SYSVOL)$') { continue }
                if ([string]$entry.Value -match 'Require(MutualAuthentication|Integrity)\s*=\s*0') {
                    $found.Add([pscustomobject]@{ Setting = "Hardened UNC Paths: $($entry.ValueName)"; Value = "$($entry.Value): Group Policy can be read from a spoofed server"; Cis = '18.6.14.1' })
                }
            }
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message $_.Exception.Message
            continue
        }
        foreach ($item in $found) {
            [pscustomobject]@{
                _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $item.Setting)
                GPO         = $policy.DisplayName
                'Linked to' = $linked
                Setting     = $item.Setting
                Value       = $item.Value
                CIS         = $item.Cis
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6017' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read weakens these security options' `
        -PassSummary 'Well done. No Group Policy object weakens authentication or anonymous access settings.' `
        -FailSummary '{0} security option(s) set by Group Policy are weaker than the CIS benchmark recommends.')
}
