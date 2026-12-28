function Get-AdsecPrivilegedGroupDefinition {
    <#
    .SYNOPSIS
    Returns the groups and accounts the pack treats as Tier 0: the objects Active Directory protects with
    AdminSDHolder, plus the principals that control domain controllers.

    .DESCRIPTION
    Each definition has Name, Scope (Builtin, Domain, Root or WellKnown) and Rid or Sid. The list follows
    Microsoft's protected accounts and groups (Appendix C of "Best Practices for Securing Active
    Directory"), with Key Admins and Enterprise Key Admins added for Windows Server 2016 and later.
    #>
    [CmdletBinding()]
    param()

    @(
        [pscustomobject]@{ Name = 'Administrators'; Scope = 'Builtin'; Sid = 'S-1-5-32-544'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Account Operators'; Scope = 'Builtin'; Sid = 'S-1-5-32-548'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Server Operators'; Scope = 'Builtin'; Sid = 'S-1-5-32-549'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Print Operators'; Scope = 'Builtin'; Sid = 'S-1-5-32-550'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Backup Operators'; Scope = 'Builtin'; Sid = 'S-1-5-32-551'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Replicator'; Scope = 'Builtin'; Sid = 'S-1-5-32-552'; Rid = $null; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Domain Admins'; Scope = 'Domain'; Sid = $null; Rid = 512; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Domain Controllers'; Scope = 'Domain'; Sid = $null; Rid = 516; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Read-only Domain Controllers'; Scope = 'Domain'; Sid = $null; Rid = 521; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Key Admins'; Scope = 'Domain'; Sid = $null; Rid = 526; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Administrator'; Scope = 'Domain'; Sid = $null; Rid = 500; Kind = 'User' }
        [pscustomobject]@{ Name = 'krbtgt'; Scope = 'Domain'; Sid = $null; Rid = 502; Kind = 'User' }
        [pscustomobject]@{ Name = 'Schema Admins'; Scope = 'Root'; Sid = $null; Rid = 518; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Enterprise Admins'; Scope = 'Root'; Sid = $null; Rid = 519; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Enterprise Key Admins'; Scope = 'Root'; Sid = $null; Rid = 527; Kind = 'Group' }
        [pscustomobject]@{ Name = 'Enterprise Read-only Domain Controllers'; Scope = 'Root'; Sid = $null; Rid = 498; Kind = 'Group' }
        [pscustomobject]@{ Name = 'SYSTEM'; Scope = 'WellKnown'; Sid = 'S-1-5-18'; Rid = $null; Kind = 'WellKnown' }
        [pscustomobject]@{ Name = 'Enterprise Domain Controllers'; Scope = 'WellKnown'; Sid = 'S-1-5-9'; Rid = $null; Kind = 'WellKnown' }
    )
}

function Get-AdsecPrivilegedPrincipal {
    <#
    .SYNOPSIS
    Returns the Tier 0 principals of the connected domain: the privileged groups, their direct and nested
    members, and the accounts made members through their primary group.

    .DESCRIPTION
    The result has:
    - Groups: each privileged group or account found, with Name, Sid and DistinguishedName;
    - Members: each member object, with Sid, Name, DistinguishedName, ObjectClass, Enabled and Via (the
      privileged groups it is in);
    - SidSet: a case-insensitive set of every privileged SID (groups, members, well-known principals and
      the ADSEC.ExtraTier0Sids setting), for deciding whether an object is Tier 0;
    - TrusteeSidSet: SidSet without the accounts and groups that are Tier 0 only through an operator
      group (Account, Server, Print or Backup Operators), for deciding whether a principal that holds a
      right is trusted. Microsoft recommends keeping the operator groups empty (ADSEC.3007 lists their
      members), so their members are protected as Tier 0 but their own permissions are still reported. The
      operator groups themselves stay trusted: their default permissions are expected. The read-only domain
      controller groups and their members are left out too;
    - NotExpanded: privileged groups whose members could not be read (forest-root groups seen from a
      child domain), so a check can say its view is partial.

    Nested membership is read with the LDAP_MATCHING_RULE_IN_CHAIN rule, which covers the connected
    domain. Members from other domains show as foreign security principals or are not expanded.
    Cached per connection.
    #>
    [CmdletBinding()]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('PrivilegedPrincipal')) { return $cache['PrivilegedPrincipal'] }

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }

    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value } else { $null }
    $rootSid = if ($context.RootDomainSid) { $context.RootDomainSid.Value } else { $null }
    $sidSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $groups = [System.Collections.Generic.List[object]]::new()
    $notExpanded = [System.Collections.Generic.List[string]]::new()
    $members = @{}

    foreach ($definition in Get-AdsecPrivilegedGroupDefinition) {
        $sid = switch ($definition.Scope) {
            'Builtin' { $definition.Sid }
            'WellKnown' { $definition.Sid }
            'Domain' { if ($domainSid) { "$domainSid-$($definition.Rid)" } }
            'Root' { if ($rootSid) { "$rootSid-$($definition.Rid)" } }
        }
        if (-not $sid) {
            $notExpanded.Add($definition.Name)
            continue
        }
        [void]$sidSet.Add($sid)
        if ($definition.Kind -eq 'WellKnown') { continue }

        # Root groups exist only in the forest root domain; from a child domain they cannot be found here.
        $found = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(objectSid=$sid)" -Attributes 'objectSid', 'sAMAccountName' | Select-Object -First 1
        if ($null -eq $found) {
            if ($definition.Scope -eq 'Root') { $notExpanded.Add($definition.Name) }
            continue
        }
        $groups.Add([pscustomobject]@{ Name = $definition.Name; Sid = $sid; DistinguishedName = $found.DistinguishedName })
        if ($definition.Kind -ne 'Group') { continue }

        $escapedDn = ConvertTo-AdsecLdapFilterValue -Value $found.DistinguishedName
        $filters = @("(memberOf:1.2.840.113556.1.4.1941:=$escapedDn)")
        if ($definition.Rid) { $filters += "(primaryGroupID=$($definition.Rid))" }
        foreach ($filter in $filters) {
            $memberEntries = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter `
                -Attributes 'objectSid', 'sAMAccountName', 'objectClass', 'userAccountControl'
            foreach ($member in $memberEntries) {
                $memberSid = ConvertTo-AdsecSid -Value $member.objectSid
                if ($null -eq $memberSid) { continue }
                $key = $memberSid.Value
                if (-not $members.ContainsKey($key)) {
                    $uac = if ($member.userAccountControl) { [long]$member.userAccountControl } else { 0 }
                    $classes = @($member.objectClass)
                    $members[$key] = [pscustomobject]@{
                        Sid               = $key
                        Name              = if ($member.sAMAccountName) { [string]$member.sAMAccountName } else { $key }
                        DistinguishedName = $member.DistinguishedName
                        ObjectClass       = [string]$classes[-1]
                        Enabled           = -not ($uac -band 0x2)
                        Via               = [System.Collections.Generic.SortedSet[string]]::new()
                    }
                }
                [void]$members[$key].Via.Add($definition.Name)
                [void]$sidSet.Add($key)
            }
        }
    }

    $operatorGroups = @('Account Operators', 'Server Operators', 'Print Operators', 'Backup Operators')
    $trusteeSidSet = [System.Collections.Generic.HashSet[string]]::new([string[]]@($sidSet), [System.StringComparer]::OrdinalIgnoreCase)
    $operatorOnly = [System.Collections.Generic.List[string]]::new()
    foreach ($member in $members.Values) {
        if (@($member.Via | Where-Object { $_ -notin $operatorGroups }).Count -eq 0) {
            [void]$trusteeSidSet.Remove($member.Sid)
            $operatorOnly.Add($member.Sid)
        }
    }

    # Read-only domain controllers are protected as Tier 0 but are not trusted to hold rights: an RODC that holds
    # a right it should not have (such as Get-Changes-All) is reported.
    $rodcGroups = @('Read-only Domain Controllers', 'Enterprise Read-only Domain Controllers')
    if ($domainSid) { [void]$trusteeSidSet.Remove("$domainSid-521") }
    if ($rootSid) { [void]$trusteeSidSet.Remove("$rootSid-498") }
    foreach ($member in $members.Values) {
        if (@($member.Via | Where-Object { $_ -notin $rodcGroups }).Count -eq 0) { [void]$trusteeSidSet.Remove($member.Sid) }
    }

    foreach ($extra in @(Get-MtSetting -Name 'ADSEC.ExtraTier0Sids' -Default @())) {
        if ([string]$extra -match '^S-1-') { [void]$sidSet.Add([string]$extra); [void]$trusteeSidSet.Add([string]$extra) }
    }

    $result = [pscustomobject]@{
        Groups        = @($groups)
        Members       = @($members.Values | Sort-Object Name)
        SidSet        = $sidSet
        TrusteeSidSet = $trusteeSidSet
        OperatorOnly  = @($operatorOnly)
        NotExpanded   = @($notExpanded)
    }
    $cache['PrivilegedPrincipal'] = $result
    return $result
}

function Test-AdsecPrivilegedSid {
    <#
    .SYNOPSIS
    Returns $true when a SID is Tier 0: in the privileged set from Get-AdsecPrivilegedPrincipal, or a
    forest-root privileged group that a child domain could not expand.

    With -AsTrustee, for a principal that holds a right: accounts and groups that are Tier 0 only through
    an operator group do not count, so their permissions are still reported.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Sid,

        [Parameter(Mandatory)]
        [pscustomobject] $Privileged,

        [switch] $AsTrustee
    )

    # Assigned directly: returned from an if expression, an empty set would become $null.
    $set = $Privileged.SidSet
    if ($AsTrustee -and $Privileged.PSObject.Properties['TrusteeSidSet'] -and $null -ne $Privileged.TrusteeSidSet) { $set = $Privileged.TrusteeSidSet }
    if ($null -eq $set) { return $false }
    if ($set.Contains($Sid)) { return $true }
    # Seen from a child domain, Enterprise Admins, Schema Admins, Enterprise Key Admins and Enterprise
    # Read-only Domain Controllers of an unknown root domain still end in their fixed RIDs.
    if ($Privileged.NotExpanded.Count -gt 0 -and $Sid -match '^S-1-5-21-\d+-\d+-\d+-(518|519|527|498)$') { return $true }
    return $false
}
