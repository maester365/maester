function Test-MtAdsecComputerInPrivilegedGroup {
    <#
    .SYNOPSIS
    Lists computer accounts in Tier 0 groups other than the domain controller groups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3009',
        Title        = 'Computer accounts should not be members of privileged groups',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Computer',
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
    $dcGroups = 'Domain Controllers', 'Read-only Domain Controllers', 'Enterprise Read-only Domain Controllers'
    # Domain Computers (relative ID 515) nested in a Tier 0 group makes every computer in the domain Tier 0.
    $domainComputers = if ($context.DomainSid) { "$($context.DomainSid.Value)-515" }
    $note = $null
    $rows = foreach ($member in $privileged.Members) {
        if ($domainComputers -and $member.Sid -eq $domainComputers) {
            $note = 'The Domain Computers group is itself a member of a privileged group, so every computer in the domain is privileged: fix that first.'
            New-AdsecAccountRow -Entry $member -Label 'Computer' -Column ([ordered]@{ 'Member of' = @($member.Via) -join ', ' })
            continue
        }
        if ($member.ObjectClass -ne 'computer') { continue }
        $groups = @($member.Via | Where-Object { $_ -notin $dcGroups })
        if ($groups.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $member -Label 'Computer' -Column ([ordered]@{ 'Member of' = $groups -join ', ' })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3009' -Rows $rows -Note $note `
        -PassSummary 'Well done. No computer account, and not the Domain Computers group, is a member of a privileged group, other than domain controllers in their own groups.' `
        -FailSummary '{0} computer account(s) are members of privileged groups.')
}
