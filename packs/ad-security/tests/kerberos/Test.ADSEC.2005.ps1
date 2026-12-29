function Test-MtAdsecDelegationToMissingService {
    <#
    .SYNOPSIS
    Lists delegation targets in the domain whose service or host cannot be found.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2005',
        Title        = 'Constrained delegation should not target services that no longer exist',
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

    $domain = ([string]$context.Domain).ToLowerInvariant()
    $known = @{}
    $filter = '(&(msDS-AllowedToDelegateTo=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'msDS-AllowedToDelegateTo', 'objectSid') {
        $missing = foreach ($target in @($account.'msDS-AllowedToDelegateTo')) {
            $hostName = Get-AdsecSpnHost -Spn $target
            if (-not $hostName) { continue }
            # Hosts in other domains cannot be looked up from this connection.
            if ($hostName.Contains('.') -and $hostName -ne $domain -and -not $hostName.EndsWith(".$domain")) { continue }
            if (-not $known.ContainsKey($target)) {
                $short = ($hostName -split '\.')[0]
                $lookup = '(|(servicePrincipalName=' + (ConvertTo-AdsecLdapFilterValue -Value $target) + ')(servicePrincipalName=HOST/' + (ConvertTo-AdsecLdapFilterValue -Value $hostName) +
                    ')(dNSHostName=' + (ConvertTo-AdsecLdapFilterValue -Value $hostName) + ')(sAMAccountName=' + (ConvertTo-AdsecLdapFilterValue -Value $short) + '$))'
                $known[$target] = $null -ne (Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $lookup -Attributes 'objectSid' | Select-Object -First 1)
            }
            if (-not $known[$target]) { $target }
        }
        if (@($missing).Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Targets not found' = Format-AdsecList -Value @($missing) })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2005' -Rows $rows `
        -PassSummary 'Well done. Every constrained delegation target in the domain belongs to an existing account or host.' `
        -FailSummary '{0} enabled account(s) delegate to services that no account in the domain has.')
}
