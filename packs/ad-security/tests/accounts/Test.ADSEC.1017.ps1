function Test-MtAdsecUnusedGmsa {
    <#
    .SYNOPSIS
    Lists enabled gMSAs that no host may use, or that have not signed in for longer than the inactivity limit.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1017',
        Title        = 'Group managed service accounts should be in use',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Low',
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
    $filter = '(&(objectClass=msDS-GroupManagedServiceAccount)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'lastLogonTimestamp', 'whenCreated', 'msDS-GroupMSAMembership', 'objectSid') {
        $readers = @()
        if ($account.'msDS-GroupMSAMembership') {
            $descriptor = try { Get-AdsecSecurityDescriptor -Bytes ([byte[]]$account.'msDS-GroupMSAMembership') } catch { $null }
            if ($descriptor) { $readers = @($descriptor.Aces | Where-Object { $_.AceQualifier -eq 'AccessAllowed' } | ForEach-Object { Get-AdsecPrincipalLabel -Sid $_.Sid.ToString() } | Select-Object -Unique) }
        }
        $lastSignIn = ConvertFrom-AdsecFileTime $account.lastLogonTimestamp
        $created = ConvertFrom-AdsecGeneralizedTime -Value $account.whenCreated
        $reasons = @(
            if ($readers.Count -eq 0) { 'No principal may retrieve its password' }
            if ($null -eq $lastSignIn) {
                if ($null -eq $created -or (Get-AdsecAgeDays $created) -gt $days) { 'Never signed in' }
            } elseif ((Get-AdsecAgeDays $lastSignIn) -gt $days) { "No sign-in for $(Get-AdsecAgeDays $lastSignIn) days" }
        )
        if ($reasons.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                Reason                       = $reasons -join '; '
                'Last sign-in'               = Format-AdsecDate $lastSignIn -Empty 'Never'
                'May retrieve the password'  = if ($readers.Count -gt 0) { Format-AdsecList -Value $readers -Max 3 } else { 'Nobody' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1017' -Rows $rows `
        -PassSummary "Well done. Every enabled group managed service account may be used by some host and has signed in within $days days." `
        -FailSummary "{0} enabled group managed service account(s) appear to be unused: no host may retrieve the password, or no sign-in for more than $days days.")
}
