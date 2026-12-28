function Test-MtAdsecRodcDomainConfiguration {
    <#
    .SYNOPSIS
    Checks the Allowed and Denied RODC Password Replication Groups, orphaned RODC krbtgt accounts, and read-only SYSVOL on each RODC.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3023',
        Title        = 'Read-only domain controller groups and accounts should keep their safe defaults',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003'),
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

    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value }
    if (-not $domainSid) { return (Complete-AdsecInvestigate -Reason 'The domain SID could not be read.') }
    $rows = [System.Collections.Generic.List[object]]::new()
    function Push-Problem([string] $Object, [string] $Problem, [string[]] $Id) { $rows.Add([pscustomobject]@{ _Ids = @($Id + $Object); Object = $Object; Problem = $Problem }) }

    $allowed = Get-AdsecObjectByRid -Rid 571
    if ($allowed) {
        foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $allowed.DistinguishedName) {
            $name = if ($member.sAMAccountName) { [string]$member.sAMAccountName } else { Get-AdsecDnLabel -DistinguishedName $member.DistinguishedName }
            Push-Problem $name 'Member of Allowed RODC Password Replication Group, so its password can be cached on every read-only domain controller.' @($member.DistinguishedName)
        }
    }
    $denied = Get-AdsecObjectByRid -Rid 572 -Attributes 'member'
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $denied) {
        Push-Problem 'Denied RODC Password Replication Group' 'The group does not exist.' @()
    } else {
        $members = [System.Collections.Generic.HashSet[string]]::new([string[]]@($denied.member | Where-Object { $_ }), [System.StringComparer]::OrdinalIgnoreCase)
        $expected = @(516, 521, 520, 512, 517, 502)
        if ($context.RootDomainSid -and $context.RootDomainSid.Value -eq $domainSid) { $expected += 519, 518 }
        else { $notes.Add('Enterprise Admins and Schema Admins belong to the forest root domain and were not checked in Denied RODC Password Replication Group.') }
        foreach ($rid in $expected) {
            $object = Get-AdsecObjectByRid -Rid $rid
            if ($object -and -not $members.Contains([string]$object.DistinguishedName)) {
                Push-Problem ([string]$object.sAMAccountName) 'Missing from Denied RODC Password Replication Group, where it is a default member.' @($object.DistinguishedName)
            }
        }
    }
    foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectClass=user)(sAMAccountName=krbtgt_*))' -Attributes 'sAMAccountName', 'msDS-KrbTgtLinkBl') {
        if (-not $account.'msDS-KrbTgtLinkBl') { Push-Problem ([string]$account.sAMAccountName) 'Read-only domain controller krbtgt account that is not linked to any read-only domain controller.' @($account.DistinguishedName) }
    }
    foreach ($rodc in @(Get-AdsecDomainController | Where-Object IsReadOnly)) {
        $subscriptions = try { @(Invoke-AdsecLdapSearch -BaseDN $rodc.DistinguishedName -Filter '(objectClass=msDFSR-Subscription)' -Attributes 'cn', 'msDFSR-ReadOnly') } catch { @() }
        foreach ($subscription in $subscriptions) {
            if ([string]$subscription.'msDFSR-ReadOnly' -ne 'TRUE') { Push-Problem $rodc.ShortName "Its DFS Replication subscription '$($subscription.cn)' (SYSVOL) is not read-only." @($rodc.DistinguishedName) }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3023' -Rows $rows -Note ($notes -join ' ') `
        -PassSummary 'Well done. The RODC password replication groups keep their defaults, no RODC krbtgt account is orphaned, and every RODC has a read-only SYSVOL.' `
        -FailSummary '{0} problem(s) found with read-only domain controller groups and accounts.')
}
