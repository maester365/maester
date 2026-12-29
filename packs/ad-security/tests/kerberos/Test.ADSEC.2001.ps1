function Test-MtAdsecConstrainedDelegation {
    <#
    .SYNOPSIS
    Lists enabled accounts that are allowed constrained delegation to other services.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2001',
        Title        = 'Accounts with constrained delegation should be reviewed',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Info',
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

    $filter = '(&(msDS-AllowedToDelegateTo=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $controllers = [System.Collections.Generic.HashSet[string]]::new([string[]]@(Get-AdsecDomainController | ForEach-Object { [string]$_.DistinguishedName }), [System.StringComparer]::OrdinalIgnoreCase)
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'userAccountControl', 'msDS-AllowedToDelegateTo', 'objectSid') {
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Domain controller'           = if ($controllers.Contains([string]$account.DistinguishedName)) { 'Yes: remove it' } else { 'No' }
                'Any authentication protocol' = if (Test-AdsecUacFlag -Entry $account -Flag 0x1000000) { 'Yes' } else { 'No' }
                'Delegates to'                = Format-AdsecList -Value @($account.'msDS-AllowedToDelegateTo')
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2001' -Rows $rows `
        -PassSummary 'No enabled account is configured for constrained delegation.' `
        -FailSummary '{0} enabled account(s) can impersonate users to the services listed. Confirm that each is still needed.')
}
