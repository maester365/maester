function Test-MtAdsecPrivilegedWithoutAdminCount {
    <#
    .SYNOPSIS
    Lists users and groups in protected groups whose adminCount is not 1.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3006',
        Title        = 'Members of protected groups should be protected by AdminSDHolder',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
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
    $protectedGroups = [System.Collections.Generic.List[string]]@('Administrators', 'Domain Admins', 'Schema Admins', 'Enterprise Admins', 'Replicator', 'Account Operators', 'Server Operators', 'Print Operators', 'Backup Operators')
    # dSHeuristics character 16 (dwAdminSDExMask) can take operator groups out of AdminSDHolder protection.
    $mask = Get-AdsecDsHeuristicChar -Value (Get-AdsecDsHeuristic) -Position 16
    $maskValue = 0
    if ($mask -and [int]::TryParse($mask, [System.Globalization.NumberStyles]::HexNumber, $null, [ref]$maskValue)) {
        if ($maskValue -band 1) { [void]$protectedGroups.Remove('Account Operators') }
        if ($maskValue -band 2) { [void]$protectedGroups.Remove('Server Operators') }
        if ($maskValue -band 4) { [void]$protectedGroups.Remove('Print Operators') }
        if ($maskValue -band 8) { [void]$protectedGroups.Remove('Backup Operators') }
    }
    $candidates = @($privileged.Members | Where-Object { $_.ObjectClass -in 'user', 'inetOrgPerson', 'group' -and @($_.Via | Where-Object { $_ -in $protectedGroups }).Count -gt 0 })
    $adminCount = @{}
    foreach ($entry in Get-AdsecObjectBySid -Sid @($candidates.Sid) -Attributes 'adminCount') { $adminCount[(ConvertTo-AdsecSid -Value $entry.objectSid).Value] = [string]$entry.adminCount }
    $rows = foreach ($member in $candidates) {
        if ($adminCount.ContainsKey($member.Sid) -and $adminCount[$member.Sid] -eq '1') { continue }
        New-AdsecAccountRow -Entry $member -Column ([ordered]@{ 'Member of' = @($member.Via | Where-Object { $_ -in $protectedGroups }) -join ', '; Type = $member.ObjectClass })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3006' -Rows $rows `
        -PassSummary 'Well done. Every user and group in a protected group has adminCount=1.' `
        -FailSummary '{0} member(s) of protected groups have not been marked by SDProp, so their permissions may not be protected.')
}
