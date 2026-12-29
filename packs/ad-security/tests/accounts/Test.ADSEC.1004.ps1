function Test-MtAdsecPreAuthNotRequired {
    <#
    .SYNOPSIS
    Checks that every enabled user account requires Kerberos pre-authentication (AS-REP roasting).
    #>
    [MaesterTest(
        Id           = 'ADSEC.1004',
        Title        = 'User accounts should require Kerberos pre-authentication',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558.004'),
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

    # userAccountControl 0x400000 (4194304) is DONT_REQ_PREAUTH.
    $filter = '(&(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=4194304)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $found = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'pwdLastSet', 'objectSid')
    $privileged = if ($found.Count -gt 0) { Get-AdsecPrivilegedPrincipal }
    $tier0 = 0
    $rows = foreach ($account in $found) {
        $sid = (ConvertTo-AdsecSid -Value $account.objectSid).Value
        $isTier0 = $privileged -and $sid -and (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged)
        if ($isTier0) { $tier0++ }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Tier 0'            = if ($isTier0) { 'Yes' } else { 'No' }
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
            })
    }
    $note = if ($tier0 -gt 0) { "$tier0 of them are Tier 0 (privileged) accounts: fix those first." }
    return (Complete-AdsecCheck -TestId 'ADSEC.1004' -Rows $rows -Note $note `
        -PassSummary 'Well done. Every enabled user account requires Kerberos pre-authentication.' `
        -FailSummary '{0} enabled account(s) do not require Kerberos pre-authentication, so anyone can request data encrypted with their password and crack it offline.')
}
