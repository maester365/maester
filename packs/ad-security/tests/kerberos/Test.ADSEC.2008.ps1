function Test-MtAdsecPrivilegedAccountDelegable {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts that are neither marked sensitive nor in Protected Users.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2008',
        Title        = 'Privileged accounts should not be delegable',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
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

    $protected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $protectedUsers = Get-AdsecObjectByRid -Rid 525
    if ($protectedUsers) {
        foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $protectedUsers.DistinguishedName -Recurse) { if ($member.Sid) { [void]$protected.Add($member.Sid) } }
    }
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'pwdLastSet') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson') { continue }
        # 0x2 ACCOUNTDISABLE; 0x100000 (1048576) NOT_DELEGATED.
        if ((Test-AdsecUacFlag -Entry $account -Flag 0x2) -or (Test-AdsecUacFlag -Entry $account -Flag 0x100000)) { continue }
        if ($protected.Contains($account.Sid)) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Tier 0 through' = $account.Via })
    }
    $note = if (-not $protectedUsers) { 'The Protected Users group was not found (it needs a Windows Server 2012 R2 or later domain controller), so only the sensitive flag was considered.' }
    return (Complete-AdsecCheck -TestId 'ADSEC.2008' -Rows $rows -Note $note `
        -PassSummary 'Well done. Every enabled Tier 0 user account is protected from delegation.' `
        -FailSummary '{0} enabled Tier 0 user account(s) can be delegated, so a compromised server trusted for delegation can act as them.')
}
