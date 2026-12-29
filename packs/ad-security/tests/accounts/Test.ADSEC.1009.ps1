function Test-MtAdsecNonDefaultPrimaryGroup {
    <#
    .SYNOPSIS
    Lists user and computer accounts whose primary group is not the default for their type.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1009',
        Title        = 'Accounts should have their default primary group',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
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

    # Defaults: Domain Users (513) for users, Domain Computers (515) for computers and managed service accounts,
    # Domain Controllers (516) and Read-only Domain Controllers (521) for domain controllers, Domain Guests (514) for Guest.
    $filter = '(&(objectClass=user)(!(primaryGroupID=513))(!(primaryGroupID=515))(!(primaryGroupID=516))(!(primaryGroupID=521)))'
    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value }
    # A primary group with a relative ID below 1000 is one of the built-in groups (Domain Admins, Schema Admins and others).
    $builtIn = 0
    $privileged = $null
    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'primaryGroupID', 'objectClass', 'objectSid', 'userAccountControl') {
        $sid = (ConvertTo-AdsecSid -Value $account.objectSid).Value
        if ([string]$account.primaryGroupID -eq '514' -and $sid -like '*-501') { continue }
        # Trust accounts (INTERDOMAIN_TRUST_ACCOUNT, 0x800) get their primary group from Windows: Domain Users before
        # Windows Server 2025, the External Trust Accounts or Forest Trust Accounts group from then on. Only a Tier 0
        # primary group is reported for them (or any group, when the privileged groups cannot be read).
        if ((Test-AdsecUacFlag -Entry $account -Flag 0x800) -and $domainSid -and $account.primaryGroupID) {
            if ($null -eq $privileged) { $privileged = Get-AdsecPrivilegedPrincipal }
            if ($null -ne $privileged -and -not (Test-AdsecPrivilegedSid -Sid "$domainSid-$($account.primaryGroupID)" -Privileged $privileged)) { continue }
        }
        $group = if ($domainSid -and $account.primaryGroupID) { Resolve-AdsecSid -Sid "$domainSid-$($account.primaryGroupID)" } else { [string]$account.primaryGroupID }
        $isBuiltIn = $account.primaryGroupID -and [int]$account.primaryGroupID -lt 1000
        if ($isBuiltIn) { $builtIn++ }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Primary group'  = $group
                'Built-in group' = if ($isBuiltIn) { 'Yes' } else { 'No' }
                Type             = Get-AdsecObjectClass -Entry $account
                Enabled          = if (Test-AdsecUacFlag -Entry $account -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    $note = if ($builtIn -gt 0) { "$builtIn of them have a built-in group (relative ID below 1000) as their primary group: fix those first." }
    return (Complete-AdsecCheck -TestId 'ADSEC.1009' -Rows $rows -Note $note `
        -PassSummary 'Well done. Every account has the default primary group for its type.' `
        -FailSummary '{0} account(s) have a primary group that is not the default for their type.')
}
