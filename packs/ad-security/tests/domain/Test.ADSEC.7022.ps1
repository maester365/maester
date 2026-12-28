function Test-MtAdsecDomainPasswordPolicy {
    <#
    .SYNOPSIS
    Checks the domain password policy for length, history, minimum age, reversible encryption and account lockout.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7022',
        Title        = 'The domain password and lockout policy should follow current guidance',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'authentication',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1110'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $policy = Get-AdsecObjectByDn -DistinguishedName $context.DefaultNamingContext -Attributes 'minPwdLength', 'pwdHistoryLength', 'minPwdAge', 'maxPwdAge', 'pwdProperties', 'lockoutThreshold', 'lockoutDuration', 'lockOutObservationWindow'
    if ($null -eq $policy -or $null -eq $policy.minPwdLength -or $null -eq $policy.lockoutThreshold) { return (Complete-AdsecInvestigate -Reason 'The domain password policy (attributes of the domain object) could not be read.') }
    # Durations are stored as negative counts of 100-nanosecond intervals; the smallest value means "never" or "until an administrator unlocks it".
    function ConvertTo-PolicyMinutes([object] $Value) {
        if ($null -eq $Value) { return $null }
        $ticks = [long]$Value
        if ($ticks -eq [long]::MinValue) { return [double]::PositiveInfinity }
        return [math]::Abs($ticks) / 600000000
    }
    function Format-PolicyDuration([double] $Minutes, [string] $Infinite) {
        if ([double]::IsPositiveInfinity($Minutes)) { return $Infinite }
        if ($Minutes -ge 1440) { return '{0:0.#} days' -f ($Minutes / 1440) }
        return '{0:0.#} minutes' -f $Minutes
    }
    $length = [int]$policy.minPwdLength
    $history = [int]$policy.pwdHistoryLength
    $threshold = [int]$policy.lockoutThreshold
    $minAge = ConvertTo-PolicyMinutes $policy.minPwdAge
    $maxAge = ConvertTo-PolicyMinutes $policy.maxPwdAge
    $duration = ConvertTo-PolicyMinutes $policy.lockoutDuration
    $window = ConvertTo-PolicyMinutes $policy.lockOutObservationWindow
    $properties = if ($null -ne $policy.pwdProperties) { [int]$policy.pwdProperties } else { 0 }
    $rows = @(
        if ($length -lt 15) { [pscustomobject]@{ Setting = 'Minimum password length'; Value = "$length characters"; Expected = '15 or more' } }
        if ($history -lt 24) { [pscustomobject]@{ Setting = 'Enforce password history'; Value = "$history passwords"; Expected = '24 or more' } }
        if ($null -ne $minAge -and $minAge -eq 0) { [pscustomobject]@{ Setting = 'Minimum password age'; Value = '0 days'; Expected = '1 day or more' } }
        if ($properties -band 16) { [pscustomobject]@{ Setting = 'Store passwords using reversible encryption'; Value = 'Enabled'; Expected = 'Disabled' } }
        if ($threshold -eq 0) { [pscustomobject]@{ Setting = 'Account lockout threshold'; Value = 'Off (0)'; Expected = '1 to 5 failed attempts' } }
        elseif ($threshold -gt 5) { [pscustomobject]@{ Setting = 'Account lockout threshold'; Value = "$threshold failed attempts"; Expected = '1 to 5 failed attempts' } }
        if ($threshold -gt 0 -and $null -ne $duration -and $duration -lt 15) { [pscustomobject]@{ Setting = 'Account lockout duration'; Value = Format-PolicyDuration $duration ''; Expected = '15 minutes or more' } }
        if ($threshold -gt 0 -and $null -ne $window -and $window -lt 15) { [pscustomobject]@{ Setting = 'Reset account lockout counter after'; Value = Format-PolicyDuration $window ''; Expected = '15 minutes or more' } }
    )
    $maxAgeText = if ($null -eq $maxAge -or $maxAge -eq 0 -or [double]::IsPositiveInfinity($maxAge)) { 'never expire' } else { 'expire after ' + (Format-PolicyDuration $maxAge '') }
    $note = "Domain policy: minimum length $length, history $history, lockout after " + $(if ($threshold) { "$threshold failed attempts" } else { 'no number of attempts (off)' }) + ". Passwords $maxAgeText; the maximum password age is reported only, because NIST and Microsoft no longer recommend forced expiry. Fine-grained password policies are not covered here."
    return (Complete-AdsecCheck -TestId 'ADSEC.7022' -Rows $rows -Note $note -NoSort `
        -PassSummary 'Well done. The domain password and lockout policy follows current guidance.' `
        -FailSummary '{0} setting(s) of the domain password and lockout policy are weaker than current guidance.')
}
