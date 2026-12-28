function Test-MtAdsecPrivilegedPasswordPolicy {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts whose effective password policy allows short or simple passwords, or stores them reversibly.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3019',
        Title        = 'Privileged accounts should be subject to a strong password policy',
        Product      = 'ad',
        Feature      = 'password-policy',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1110'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty', 'ActiveDirectory:Ldap:msDS-PasswordSettings:ReadProperty'),
        Tag          = ('ADSEC', 'PrivilegedAccess')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $minimum = 15
    $domain = Get-AdsecObjectByDn -DistinguishedName $context.DefaultNamingContext -Attributes 'minPwdLength', 'pwdProperties'
    if ($null -eq $domain -or $null -eq $domain.minPwdLength -or $null -eq $domain.pwdProperties) { return (Complete-AdsecInvestigate -Reason 'The domain password policy (minPwdLength and pwdProperties on the domain object) could not be read.') }
    $policies = @{}
    $policies[''] = [pscustomobject]@{
        Name       = 'Domain password policy'
        Length     = [int]$domain.minPwdLength
        Reversible = ([int]$domain.pwdProperties -band 16) -ne 0
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'distinguishedName') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson') { continue }
        if ((Test-AdsecUacFlag -Entry $account -Flag 0x2) -or $account.Sid -like '*-502') { continue }
        # msDS-ResultantPSO is constructed: read it from the account itself.
        $entry = Get-AdsecObjectByDn -DistinguishedName $account.DistinguishedName -Attributes 'msDS-ResultantPSO'
        if ($null -eq $entry) { $unchecked.Add("$($account.sAMAccountName): the account could not be read."); continue }
        $pso = [string]$entry.'msDS-ResultantPSO'
        if (-not $policies.ContainsKey($pso)) {
            $settings = Get-AdsecObjectByDn -DistinguishedName $pso -Attributes 'name', 'msDS-MinimumPasswordLength', 'msDS-PasswordReversibleEncryptionEnabled'
            $policies[$pso] = if ($settings -and $null -ne $settings.'msDS-MinimumPasswordLength') {
                [pscustomobject]@{
                    Name       = "Fine-grained policy $($settings.name)"
                    Length     = [int]$settings.'msDS-MinimumPasswordLength'
                            Reversible = [string]$settings.'msDS-PasswordReversibleEncryptionEnabled' -eq 'TRUE'
                }
            }
        }
        $policy = $policies[$pso]
        if ($null -eq $policy) { $unchecked.Add("$($account.sAMAccountName): its fine-grained password policy $pso could not be read."); continue }
        $weaknesses = @(
            if ($policy.Length -lt $minimum) { "Minimum length $($policy.Length)" }
            if ($policy.Reversible) { 'Reversible encryption' }
        )
        if ($weaknesses.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through' = $account.Via
                Policy           = $policy.Name
                Weaknesses       = $weaknesses -join '; '
            })
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.3019' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'account(s)' `
        -NothingFound 'No Tier 0 account that could be read has a weak password policy' `
        -PassSummary "Well done. Every enabled Tier 0 user account is subject to a password policy requiring at least $minimum characters, without reversible encryption." `
        -FailSummary "{0} enabled Tier 0 user account(s) are subject to a password policy that allows passwords shorter than $minimum characters, or stored reversibly.")
}
