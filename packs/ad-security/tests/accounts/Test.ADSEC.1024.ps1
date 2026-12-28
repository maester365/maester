function Test-MtAdsecWeakFineGrainedPolicy {
    <#
    .SYNOPSIS
    Lists fine-grained password policies whose length, history, reversible encryption or lockout setting is weaker than the domain password policy or current guidance.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1024',
        Title        = 'Fine-grained password policies should not be weaker than the domain policy or current guidance',
        Product      = 'ad',
        Feature      = 'password-policy',
        Area         = 'authentication',
        ResourceType = 'Policy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1110'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:msDS-PasswordSettings:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $container = "CN=Password Settings Container,CN=System,$($context.DefaultNamingContext)"
    if ($null -eq (Get-AdsecObjectByDn -DistinguishedName $container -Attributes 'cn')) {
        return (Complete-AdsecInvestigate -Reason "The Password Settings Container ($container) could not be read. By default only Domain Admins can read fine-grained password policies.")
    }
    $domain = Get-AdsecObjectByDn -DistinguishedName $context.DefaultNamingContext -Attributes 'minPwdLength', 'pwdHistoryLength', 'pwdProperties', 'lockoutThreshold'
    if ($null -eq $domain -or $null -eq $domain.minPwdLength -or $null -eq $domain.lockoutThreshold) { return (Complete-AdsecInvestigate -Reason 'The domain password policy (attributes of the domain object) could not be read.') }
    $base = [pscustomobject]@{
        Length     = [int]$domain.minPwdLength
        History    = [int]$domain.pwdHistoryLength
        Reversible = ([int]$domain.pwdProperties -band 16) -ne 0
        Threshold  = [int]$domain.lockoutThreshold
    }
    function Format-Lockout([int] $Threshold) { if ($Threshold -eq 0) { 'Off (0)' } else { "$Threshold failed attempts" } }
    function Format-Reversible([bool] $On) { if ($On) { 'Enabled' } else { 'Disabled' } }
    $unused = [System.Collections.Generic.List[string]]::new()
    $checked = 0
    $rows = foreach ($policy in Invoke-AdsecLdapSearch -BaseDN $container -Scope OneLevel -Filter '(objectClass=msDS-PasswordSettings)' -Attributes 'name', 'msDS-PasswordSettingsPrecedence', 'msDS-MinimumPasswordLength', 'msDS-PasswordHistoryLength', 'msDS-PasswordReversibleEncryptionEnabled', 'msDS-LockoutThreshold', 'msDS-PSOAppliesTo') {
        $name = [string]$policy.name
        $targets = @($policy.'msDS-PSOAppliesTo' | Where-Object { $_ })
        if ($targets.Count -eq 0) { $unused.Add($name); continue }
        $checked++
        $length = [int]$policy.'msDS-MinimumPasswordLength'
        $history = [int]$policy.'msDS-PasswordHistoryLength'
        $reversible = [string]$policy.'msDS-PasswordReversibleEncryptionEnabled' -eq 'TRUE'
        $threshold = [int]$policy.'msDS-LockoutThreshold'
        $settings = @(
            [pscustomobject]@{ Setting = 'Minimum password length'; Value = "$length characters"; Domain = "$($base.Length) characters"; Expected = '15 or more'
                Weaker = $length -lt $base.Length; Below = $length -lt 15 }
            [pscustomobject]@{ Setting = 'Enforce password history'; Value = "$history passwords"; Domain = "$($base.History) passwords"; Expected = '24 or more'
                Weaker = $history -lt $base.History; Below = $history -lt 24 }
            [pscustomobject]@{ Setting = 'Store passwords using reversible encryption'; Value = Format-Reversible $reversible; Domain = Format-Reversible $base.Reversible; Expected = 'Disabled'
                Weaker = $reversible -and -not $base.Reversible; Below = $reversible }
            [pscustomobject]@{ Setting = 'Account lockout threshold'; Value = Format-Lockout $threshold; Domain = Format-Lockout $base.Threshold; Expected = '1 to 5 failed attempts'
                Weaker = $base.Threshold -gt 0 -and ($threshold -eq 0 -or $threshold -gt $base.Threshold); Below = $threshold -eq 0 -or $threshold -gt 5 }
        )
        $appliesTo = Format-AdsecList -Value @($targets | ForEach-Object { Get-AdsecDnLabel -DistinguishedName $_ }) -Max 3
        foreach ($setting in $settings) {
            if (-not ($setting.Weaker -or $setting.Below)) { continue }
            [pscustomobject]@{
                _Ids            = @([string]$policy.DistinguishedName, $name)
                Policy          = $name
                Precedence      = [string]$policy.'msDS-PasswordSettingsPrecedence'
                'Applies to'    = $appliesTo
                Setting         = $setting.Setting
                Value           = $setting.Value
                'Domain policy' = $setting.Domain
                Expected        = $setting.Expected
                Problem         = @(if ($setting.Weaker) { 'Weaker than the domain policy' }; if ($setting.Below) { 'Weaker than current guidance' }) -join '; '
            }
        }
    }
    $note = if ($unused.Count -gt 0) { "These fine-grained password policies apply to no one and were not checked: $($unused -join ', ')." }
    return (Complete-AdsecCheck -TestId 'ADSEC.1024' -Rows $rows -Note $note -NoSort `
        -PassSummary $(if ($checked) { "Well done. The $checked fine-grained password policy(ies) in use are no weaker than the domain policy or current guidance." } else { 'No fine-grained password policy applies to any user or group, so the domain policy applies to every account (see ADSEC.7022).' }) `
        -FailSummary '{0} setting(s) of fine-grained password policies are weaker than the domain policy or current guidance.')
}
