function Test-MtAdsecDelegationToDomainController {
    <#
    .SYNOPSIS
    Lists enabled accounts whose constrained delegation targets a service on a domain controller.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2003',
        Title        = 'No account should be allowed to delegate to domain controller services',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Critical',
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

    $hosts = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($dc in Get-AdsecDomainController) {
        if ($dc.dNSHostName) { [void]$hosts.Add([string]$dc.dNSHostName) }
        if ($dc.ShortName) { [void]$hosts.Add([string]$dc.ShortName) }
    }
    if ($hosts.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller computer account could be read, so delegation targets cannot be checked.') }
    $filter = '(&(msDS-AllowedToDelegateTo=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'userAccountControl', 'msDS-AllowedToDelegateTo', 'objectSid') {
        $targets = @(@($account.'msDS-AllowedToDelegateTo') | Where-Object { $hosts.Contains((Get-AdsecSpnHost -Spn $_)) })
        if ($targets.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Any authentication protocol' = if (Test-AdsecUacFlag -Entry $account -Flag 0x1000000) { 'Yes' } else { 'No' }
                'Domain controller services'  = Format-AdsecList -Value $targets
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2003' -Rows $rows `
        -PassSummary 'Well done. No enabled account can delegate to a service on a domain controller.' `
        -FailSummary '{0} enabled account(s) can impersonate users to services on a domain controller, which can give control of the domain.')
}
