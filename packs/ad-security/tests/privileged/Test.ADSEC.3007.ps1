function Test-MtAdsecOperatorGroupMembers {
    <#
    .SYNOPSIS
    Lists members of Account Operators, Server Operators, Print Operators and Backup Operators.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3007',
        Title        = 'Operator groups should be empty',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read.') }
    $operators = 'Account Operators', 'Server Operators', 'Print Operators', 'Backup Operators'
    $rows = foreach ($member in $privileged.Members) {
        $groups = @($member.Via | Where-Object { $_ -in $operators })
        if ($groups.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $member -Label 'Member' -Column ([ordered]@{ Groups = $groups -join ', '; Type = $member.ObjectClass; Enabled = if ($member.Enabled) { 'Yes' } else { 'No' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3007' -Rows $rows `
        -PassSummary 'Well done. The operator groups are empty.' `
        -FailSummary '{0} account(s) or group(s) are members of an operator group.')
}
