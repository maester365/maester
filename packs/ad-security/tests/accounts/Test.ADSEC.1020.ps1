function Test-MtAdsecInactiveUser {
    <#
    .SYNOPSIS
    Lists enabled user accounts outside Tier 0 that have neither signed in nor changed their password for ADSEC.InactiveDays.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1020',
        Title        = 'User accounts that are not used should be disabled',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'identity-lifecycle',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $days = Get-AdsecSettingNumber -Name 'ADSEC.InactiveDays' -Default 45
    $privileged = Get-AdsecPrivilegedPrincipal
    # Enabled people (not computers, gMSAs or trust accounts: 0x2 ACCOUNTDISABLE, 0x800 INTERDOMAIN_TRUST_ACCOUNT).
    $filter = '(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(userAccountControl:1.2.840.113556.1.4.803:=2048)))'
    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'objectSid', 'objectClass', 'userAccountControl', 'lastLogonTimestamp', 'pwdLastSet', 'whenCreated')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Enabled user accounts could not be searched for.')
    }
    $counted = 0
    $rows = foreach ($entry in $entries) {
        $sid = ConvertTo-AdsecSid -Value $entry.objectSid
        # Tier 0 accounts are reported by ADSEC.3003.
        if ($sid -and $privileged -and (Test-AdsecPrivilegedSid -Sid $sid.Value -Privileged $privileged)) { continue }
        $counted++
        $created = ConvertFrom-AdsecGeneralizedTime $entry.whenCreated
        if ($created -and (Get-AdsecAgeDays $created) -le 14) { continue }
        $last = ConvertFrom-AdsecFileTime $entry.lastLogonTimestamp
        $lastAge = Get-AdsecAgeDays $last
        if ($null -ne $lastAge -and $lastAge -le $days) { continue }
        # A recent password change means someone is using the account, even without an interactive sign-in recorded.
        $set = ConvertFrom-AdsecFileTime $entry.pwdLastSet
        $setAge = Get-AdsecAgeDays $set
        if ($null -ne $setAge -and $setAge -le $days) { continue }
        New-AdsecAccountRow -Entry $entry -NoDistinguishedName -Column ([ordered]@{
                'Last sign-in'      = Format-AdsecDate $last
                'Password last set' = Format-AdsecDate $set
                Created             = Format-AdsecDate $created -Empty ''
            })
    }
    $rows = @($rows)
    $notes = @(
        if ($null -eq $privileged) { 'The privileged groups could not be read, so Tier 0 accounts are listed here too.' }
        if ($rows.Count -gt 0 -and $counted -gt 0) {
            $share = [math]::Round(100 * $rows.Count / $counted, 1)
            $grade = if ($share -gt 25) { ' ANSSI rates more than 25% of accounts unused as its most serious level (grade 1): treat this as High.' } elseif ($share -gt 5) { ' ANSSI flags more than 5% of accounts unused.' } else { '' }
            "$share% of the $counted enabled user account(s) outside Tier 0 are unused.$grade"
        }
    )
    return (Complete-AdsecCheck -TestId 'ADSEC.1020' -Rows $rows -Note ($notes -join ' ') `
        -PassSummary "Well done. Every enabled user account outside Tier 0 has signed in or changed its password within the last $days days." `
        -FailSummary "{0} enabled user account(s) have neither signed in nor changed their password for more than $days days.")
}
