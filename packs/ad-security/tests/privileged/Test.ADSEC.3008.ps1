function Test-MtAdsecSchemaAdminsMembers {
    <#
    .SYNOPSIS
    Lists members of the Schema Admins group.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3008',
        Title        = 'Schema Admins should be empty',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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
    if ($privileged.NotExpanded -contains 'Schema Admins') {
        return (Complete-AdsecInvestigate -Reason 'Schema Admins is in the forest root domain, which this connection cannot read. Run the check against the forest root domain.')
    }
    $rows = foreach ($member in $privileged.Members | Where-Object { $_.Via -contains 'Schema Admins' }) {
        New-AdsecAccountRow -Entry $member -Label 'Member' -Column ([ordered]@{ Type = $member.ObjectClass; Enabled = if ($member.Enabled) { 'Yes' } else { 'No' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3008' -Rows $rows `
        -PassSummary 'Well done. Schema Admins is empty.' `
        -FailSummary 'Schema Admins has {0} member(s).')
}
