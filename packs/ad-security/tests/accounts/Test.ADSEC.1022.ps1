function Test-MtAdsecComputerHostNameMismatch {
    <#
    .SYNOPSIS
    Lists computer accounts whose dNSHostName does not match their sAMAccountName.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1022',
        Title        = 'Computer accounts should have a DNS host name that matches their account name',
        Product      = 'ad',
        Feature      = 'computers',
        Area         = 'authentication',
        ResourceType = 'Computer',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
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

    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=computer)(dNSHostName=*))' -Attributes 'sAMAccountName', 'dNSHostName', 'userAccountControl', 'objectSid')
    } catch {
        return (Complete-AdsecInvestigate -Reason "Computer accounts could not be read: $($_.Exception.Message)")
    }
    $rows = foreach ($entry in $entries) {
        $name = ([string]$entry.sAMAccountName).TrimEnd('$')
        $hostLabel = (([string]$entry.dNSHostName) -split '\.')[0]
        # Account names are cut to 15 characters; host names are not.
        $short = if ($hostLabel.Length -gt 15) { $hostLabel.Substring(0, 15) } else { $hostLabel }
        if ($name -ieq $hostLabel -or $name -ieq $short) { continue }
        New-AdsecAccountRow -Entry $entry -Label 'Computer' -Column ([ordered]@{ 'DNS host name' = [string]$entry.dNSHostName; Enabled = if (Test-AdsecUacFlag -Entry $entry -Flag 0x2) { 'No' } else { 'Yes' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1022' -Rows $rows `
        -PassSummary 'Well done. Every computer account has a DNS host name that matches its account name.' `
        -FailSummary '{0} computer account(s) have a DNS host name that does not match their account name.')
}
