function Test-MtAdsecPasswordAgeReset {
    <#
    .SYNOPSIS
    Lists privileged and service accounts whose password age was reset after the password itself last changed.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9014',
        Title        = 'Passwords should not be marked as changed without being changed',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $tolerance = [timespan]::FromMinutes(2)
    $accounts = [ordered]@{}
    foreach ($account in Get-AdsecTier0Account -Attributes 'pwdLastSet', 'objectSid') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        $accounts[[string]$account.DistinguishedName] = $account
    }
    $allUsers = [string](Get-MtSetting -Name 'ADSEC.PasswordAgeResetAllUsers' -Default $false) -eq 'True'
    $filter = if ($allUsers) { '(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))' }
    else { '(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(|(adminCount=1)(servicePrincipalName=*)))' }
    foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'objectSid', 'userAccountControl') {
        if (-not $accounts.Contains([string]$account.DistinguishedName)) { $accounts[[string]$account.DistinguishedName] = $account }
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($account in $accounts.Values) {
        # pwdLastSet 0 means "must change at next sign-in", which is not a reset of the password age.
        if (-not $account.pwdLastSet -or [string]$account.pwdLastSet -eq '0') { continue }
        $metadata = Get-AdsecAttributeMetadata -DistinguishedName $account.DistinguishedName
        if ($null -eq $metadata) { $unchecked.Add("$($account.sAMAccountName): its replication metadata could not be read."); continue }
        $ageSet = $metadata['pwdlastset']
        $password = $metadata['unicodepwd']
        if ($null -eq $ageSet -or $null -eq $password -or $null -eq $ageSet.Changed -or $null -eq $password.Changed) { continue }
        if ($ageSet.Changed - $password.Changed -le $tolerance) { continue }
        $sid = (ConvertTo-AdsecSid -Value $account.objectSid).Value
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Tier 0'                  = if ($sid -and (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged)) { 'Yes' } else { 'No' }
                'Password last changed'   = Format-AdsecDate -Date $password.Changed
                'Password age reset'      = Format-AdsecDate -Date $ageSet.Changed
                'Reset on'                = $ageSet.OriginatingDc
            })
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.9014' -Rows $rows -Unchecked $unchecked -UncheckedNoun 'account(s)' `
        -NothingFound 'No account that could be read had its password age reset without a new password' `
        -PassSummary "Well done. None of the $($accounts.Count) $(if ($allUsers) { 'user' } else { 'privileged and service' }) account(s) checked had its password age reset without a new password." `
        -FailSummary '{0} privileged or service account(s) had their password age reset after their password last changed, so they look recently changed but keep an old password.')
}
