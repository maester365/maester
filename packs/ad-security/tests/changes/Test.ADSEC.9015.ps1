function Test-MtAdsecUpnNameCollision {
    <#
    .SYNOPSIS
    Lists accounts whose userPrincipalName is the sAMAccountName of a different account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9015',
        Title        = 'No account should have a user principal name equal to another account''s name',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002', 'T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Changes')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(sAMAccountName=*)' -Attributes 'sAMAccountName', 'userPrincipalName', 'objectSid', 'objectClass', 'userAccountControl')
    } catch {
        return (Complete-AdsecInvestigate -Reason "Accounts could not be read: $($_.Exception.Message)")
    }
    $byName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) { $byName[[string]$entry.sAMAccountName] = $entry }
    $rows = foreach ($entry in $entries | Where-Object { $_.userPrincipalName }) {
        $upn = [string]$entry.userPrincipalName
        foreach ($candidate in $upn, "$upn`$") {
            if (-not $byName.ContainsKey($candidate)) { continue }
            $other = $byName[$candidate]
            if ($other.DistinguishedName -eq $entry.DistinguishedName) { continue }
            New-AdsecAccountRow -Entry $entry -Column ([ordered]@{ 'User principal name' = $upn; 'Same as the name of' = [string]$other.sAMAccountName; 'Other account type' = Get-AdsecObjectClass -Entry $other })
            break
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9015' -Rows $rows `
        -PassSummary 'Well done. No user principal name is the account name of another account.' `
        -FailSummary '{0} account(s) have a user principal name equal to the name of a different account.')
}
