function Test-MtAdsecProtocolTransition {
    <#
    .SYNOPSIS
    Lists enabled accounts trusted to delegate with any authentication protocol (protocol transition).
    #>
    [MaesterTest(
        Id           = 'ADSEC.2002',
        Title        = 'Accounts should not use constrained delegation with any authentication protocol',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    # userAccountControl 0x1000000 (16777216) is TRUSTED_TO_AUTH_FOR_DELEGATION.
    $filter = '(&(userAccountControl:1.2.840.113556.1.4.803:=16777216)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'msDS-AllowedToDelegateTo', 'objectSid') {
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Delegates to' = Format-AdsecList -Value @($account.'msDS-AllowedToDelegateTo') })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2002' -Rows $rows `
        -PassSummary 'Well done. No enabled account is trusted to delegate with any authentication protocol.' `
        -FailSummary '{0} enabled account(s) can impersonate any user without that user signing in (protocol transition).')
}
