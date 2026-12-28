function Test-MtAdsecProtectedUsersInUse {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts without a service principal name that are not in the Protected Users group.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2012',
        Title        = 'Privileged user accounts should be members of Protected Users',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1550'),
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

    $group = Get-AdsecObjectByRid -Rid 525
    if ($null -eq $group) {
        $rows = [pscustomobject]@{ Account = 'Protected Users'; 'Tier 0 through' = ''; Finding = 'The group does not exist: the domain has no Windows Server 2012 R2 or later domain controller holding the PDC emulator role.' }
        return (Complete-AdsecCheck -TestId 'ADSEC.2012' -Rows $rows -PassSummary 'Not applicable.' -FailSummary 'The Protected Users group does not exist.')
    }
    $protected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName -Recurse) { if ($member.Sid) { [void]$protected.Add($member.Sid) } }
    $skipped = 0
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'servicePrincipalName') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson') { continue }
        # krbtgt (502) cannot sign in; the built-in Administrator (500) is often the break-glass account.
        if ((Test-AdsecUacFlag -Entry $account -Flag 0x2) -or $account.Sid -like '*-502' -or $account.Sid -like '*-500') { continue }
        if ($protected.Contains($account.Sid)) { continue }
        # Protected Users stops services from working: accounts with an SPN are left to ADSEC.2013.
        if (@($account.servicePrincipalName | Where-Object { $_ }).Count -gt 0) { $skipped++; continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Tier 0 through' = $account.Via; Finding = 'Not in Protected Users' })
    }
    $note = if ($skipped -gt 0) { "$skipped Tier 0 account(s) with a service principal name were left out, because Protected Users would stop their services; ADSEC.2013 lists them." }
    return (Complete-AdsecCheck -TestId 'ADSEC.2012' -Rows $rows -Note $note `
        -PassSummary 'Well done. Every enabled Tier 0 user account without a service principal name is in Protected Users.' `
        -FailSummary '{0} enabled Tier 0 user account(s) are not in the Protected Users group.')
}
