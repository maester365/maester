function Get-AdsecWellKnownGuid {
    <#
    .SYNOPSIS
    Returns the GUID of a schema attribute, class or extended right by name: from the forest's schema when
    it has been read, else from the fixed GUIDs of the default schema. $null when unknown.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Name
    )

    $map = Get-AdsecSchemaGuidMap
    if ($map -and $map.ByName.ContainsKey($Name)) { return [guid]$map.ByName[$Name] }
    # Fixed in the default schema and extended rights (MS-ADA and MS-ADTS).
    $fixed = @{
        'member'                                   = 'bf9679c0-0de6-11d0-a285-00aa003049e2'
        'servicePrincipalName'                     = 'f3a64788-5306-11d1-a9c5-0000f80367c1'
        'userPrincipalName'                        = '28630ebf-41d5-11d1-a9c1-0000f80367c1'
        'msDS-KeyCredentialLink'                   = '5b47d60f-6090-40b2-9f37-2a4de88f3063'
        'msDS-AllowedToActOnBehalfOfOtherIdentity' = '3f78c3e5-f79a-46bd-a0b8-9d18116ddc79'
        'msDS-AllowedToDelegateTo'                 = '800d94d7-b7a1-42a1-b14d-7cae1423d07f'
        'userAccountControl'                       = 'bf967a68-0de6-11d0-a285-00aa003049e2'
        'scriptPath'                               = 'bf9679a8-0de6-11d0-a285-00aa003049e2'
        'altSecurityIdentities'                    = '00fbf30c-91fe-11d1-aebc-0000f80367c1'
        'gPLink'                                   = 'f30e3bbe-9ff0-11d1-b603-0000f80367c1'
        'gPCFileSysPath'                           = 'f30e3bc1-9ff0-11d1-b603-0000f80367c1'
        'User-Force-Change-Password'               = '00299570-246d-11d0-a768-00aa006e0529'
        'Reanimate-Tombstones'                     = '45ec5156-db7e-47bb-b53f-dbeb2d03c40f'
        'DS-Install-Replica'                       = '9923a32a-3607-11d2-b9be-0000f87a36b2'
        'primaryGroupID'                           = 'bf967a00-0de6-11d0-a285-00aa003049e2'
        'Certificate-Enrollment'                   = '0e10c968-78fb-11d2-90d4-00c04f79dc55'
        'Certificate-AutoEnrollment'               = 'a05b8cc2-17bc-4802-a710-e7c15ab866a2'
        'computer'                                 = 'bf967a86-0de6-11d0-a285-00aa003049e2'
        'user'                                     = 'bf967aba-0de6-11d0-a285-00aa003049e2'
        'group'                                    = 'bf967a9c-0de6-11d0-a285-00aa003049e2'
        'organizationalUnit'                       = 'bf967aa5-0de6-11d0-a285-00aa003049e2'
        'container'                                = 'bf967a8b-0de6-11d0-a285-00aa003049e2'
        'domainDNS'                                = '19195a5b-6da0-11d0-afd3-00c04fd930c9'
    }
    if ($fixed.ContainsKey($Name)) { return [guid]$fixed[$Name] }
    return $null
}

function Get-AdsecControlRight {
    <#
    .SYNOPSIS
    Names the rights an allow ACE grants that let a principal take control of an object: full control,
    changing permissions or owner, writing every property or one of the sensitive properties given,
    extended rights such as resetting the password, adding members, and creating given child classes.

    .DESCRIPTION
    A right on a property counts when the ACE names the property, the property set the property belongs to
    (from the schema), or no property at all. GENERIC_WRITE counts as writing every property. Rights an
    ACE only passes down (inherit-only) are included only with -IncludeInheritOnly. Deny ACEs grant nothing
    here; they are not subtracted.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Ace,

        # Sensitive attributes (lDAPDisplayName) whose write access counts.
        [string[]] $Property = @('member', 'servicePrincipalName', 'userPrincipalName', 'msDS-KeyCredentialLink',
            'msDS-AllowedToActOnBehalfOfOtherIdentity', 'msDS-AllowedToDelegateTo', 'userAccountControl', 'scriptPath', 'altSecurityIdentities'),

        # Extended rights whose control access counts.
        [string[]] $ExtendedRight = @('User-Force-Change-Password'),

        # Child classes whose creation counts.
        [string[]] $ChildClass = @(),

        # Count write access to every property, every validated write and every extended right.
        [bool] $IncludeAll = $true,

        [switch] $IncludeInheritOnly
    )

    if ($Ace.AceQualifier -ne 'AccessAllowed') { return }
    if ($Ace.InheritOnly -and -not $IncludeInheritOnly) { return }

    $bits = Get-AdsecAccessMaskBit
    $mask = [long]$Ace.AccessMask
    if (($mask -band $bits.GenericAll) -or (($mask -band $bits.FullControl) -eq $bits.FullControl)) { return 'GenericAll' }
    if ($mask -band $bits.GenericWrite) { $mask = $mask -bor $bits.WriteProperty -bor $bits.Self }

    $anyObject = $Ace.ObjectType -eq [guid]::Empty

    if ($mask -band $bits.WriteDacl) { 'WriteDacl' }
    if ($mask -band $bits.WriteOwner) { 'WriteOwner' }
    if ($mask -band $bits.WriteProperty) {
        if ($anyObject) { if ($IncludeAll) { 'WriteProperty (all properties)' } }
        else { foreach ($name in $Property) { if (Test-AdsecAceTarget -Ace $Ace -Name $name -UsePropertySet) { "WriteProperty ($name)" } } }
    }
    if ($mask -band $bits.Self) {
        if ($anyObject) { if ($IncludeAll -and $Property -contains 'member') { 'Self (add self to group)' } }
        elseif ($Property -contains 'member' -and (Test-AdsecAceTarget -Ace $Ace -Name 'member')) { 'Self (add self to group)' }
    }
    if ($mask -band $bits.ControlAccess) {
        if ($anyObject) { if ($IncludeAll) { 'ControlAccess (all extended rights)' } }
        else { foreach ($name in $ExtendedRight) { if (Test-AdsecAceTarget -Ace $Ace -Name $name -UsePropertySet) { "ControlAccess ($name)" } } }
    }
    if (($mask -band $bits.CreateChild) -and $ChildClass.Count -gt 0) {
        if ($anyObject) { 'CreateChild (all classes)' }
        else { foreach ($name in $ChildClass) { if (Test-AdsecAceTarget -Ace $Ace -Name $name) { "CreateChild ($name)" } } }
    }
}

function Test-AdsecAceTarget {
    <#
    .SYNOPSIS
    Returns $true when an object ACE is scoped to the named attribute, class or extended right, or (with
    -UsePropertySet) to the property set that attribute belongs to.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Ace,

        [Parameter(Mandatory)]
        [string] $Name,

        [switch] $UsePropertySet
    )

    $guid = Get-AdsecWellKnownGuid -Name $Name
    if ($null -eq $guid) { return $false }
    if ($Ace.ObjectType -eq $guid) { return $true }
    if ($UsePropertySet) {
        $map = Get-AdsecSchemaGuidMap
        if ($map -and $map.ByGuid.ContainsKey($guid.ToString())) {
            $set = $map.ByGuid[$guid.ToString()].PropertySet
            if ($set -and $Ace.ObjectType -eq [guid]$set) { return $true }
        }
    }
    return $false
}

function Get-AdsecControlPrincipal {
    <#
    .SYNOPSIS
    Returns, for one security descriptor, the principals outside Tier 0 that hold control rights
    (Get-AdsecControlRight), one object per principal with Sid, Rights and AppliesTo.

    .DESCRIPTION
    Left out: Tier 0 principals, SELF, CREATOR OWNER, OWNER RIGHTS, Enterprise Domain Controllers and SYSTEM,
    and any SIDs in -ExpectedSid. With -IncludeOwner, a non-Tier 0 owner is reported with the right
    "Owner (can change permissions)". With -ExplicitOnly, inherited ACEs are skipped, so a delegation is
    reported once, where it was set. AppliesTo names the classes the ACEs are limited to ("all objects"
    when not limited).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Descriptor,

        [Parameter(Mandatory)]
        [pscustomobject] $Privileged,

        [string[]] $ExpectedSid = @(),

        [hashtable] $RightParameters = @{},

        [switch] $IncludeOwner,

        [switch] $ExplicitOnly,

        # Count only ACEs that apply to every class or to one of these classes (lDAPDisplayName).
        [string[]] $AppliesToClass = @(),

        [switch] $IncludeInheritOnly
    )

    $skip = [System.Collections.Generic.HashSet[string]]::new([string[]](@('S-1-5-10', 'S-1-3-0', 'S-1-3-4', 'S-1-5-9', 'S-1-5-18') + @($ExpectedSid)), [System.StringComparer]::OrdinalIgnoreCase)
    $map = Get-AdsecSchemaGuidMap
    $found = [ordered]@{}
    $grants = [System.Collections.Generic.List[object]]::new()

    foreach ($ace in $Descriptor.Aces) {
        if ($ExplicitOnly -and $ace.IsInherited) { continue }
        $sid = $ace.Sid.ToString()
        if ($skip.Contains($sid) -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $Privileged -AsTrustee)) { continue }
        if ($AppliesToClass.Count -gt 0 -and $ace.InheritedObjectType -ne [guid]::Empty) {
            $classMatch = @($AppliesToClass | Where-Object { (Get-AdsecWellKnownGuid -Name $_) -eq $ace.InheritedObjectType })
            if ($classMatch.Count -eq 0) { continue }
        }
        $rights = @(Get-AdsecControlRight -Ace $ace -IncludeInheritOnly:$IncludeInheritOnly @RightParameters)
        if ($rights.Count -eq 0) { continue }
        $appliesTo = if ($ace.InheritedObjectType -eq [guid]::Empty) { 'all objects' }
        elseif ($map -and $map.ByGuid.ContainsKey($ace.InheritedObjectType.ToString())) { "$($map.ByGuid[$ace.InheritedObjectType.ToString()].Name) objects" }
        else { "objects of class $($ace.InheritedObjectType)" }
        $grants.Add([pscustomobject]@{ Sid = $sid; Rights = $rights; AppliesTo = $appliesTo })
    }

    if ($IncludeOwner -and $Descriptor.Owner) {
        $owner = $Descriptor.Owner.ToString()
        if (-not $skip.Contains($owner) -and -not (Test-AdsecPrivilegedSid -Sid $owner -Privileged $Privileged -AsTrustee)) {
            $grants.Add([pscustomobject]@{ Sid = $owner; Rights = @('Owner (can change permissions)'); AppliesTo = 'this object' })
        }
    }
    foreach ($grant in $grants) {
        if (-not $found.Contains($grant.Sid)) {
            $found[$grant.Sid] = [pscustomobject]@{
                Sid       = $grant.Sid
                Rights    = [System.Collections.Generic.SortedSet[string]]::new()
                AppliesTo = [System.Collections.Generic.SortedSet[string]]::new()
            }
        }
        foreach ($right in $grant.Rights) { [void]$found[$grant.Sid].Rights.Add($right) }
        [void]$found[$grant.Sid].AppliesTo.Add($grant.AppliesTo)
    }
    $found.Values
}

function Get-AdsecPrincipalLabel {
    <#
    .SYNOPSIS
    Returns a principal's name for a result table, marking SIDs that no longer resolve.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Sid
    )

    $name = Resolve-AdsecSid -Sid $Sid
    if ($name -eq $Sid) { return "Unresolved $Sid (possibly deleted)" }
    return $name
}

function Get-AdsecOrganizationalContainer {
    <#
    .SYNOPSIS
    Returns the containers where permissions are usually delegated: the domain root, every OU, and the
    default Users, Computers and Managed Service Accounts containers, with their security descriptors.
    #>
    [CmdletBinding()]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return }
    $root = $context.DefaultNamingContext
    $containers = @(
        Invoke-AdsecLdapSearch -BaseDN $root -Scope Base -Filter '(objectClass=*)' -Attributes 'nTSecurityDescriptor' -SecurityDescriptor
        Invoke-AdsecLdapSearch -BaseDN $root -Filter '(objectCategory=organizationalUnit)' -Attributes 'nTSecurityDescriptor' -SecurityDescriptor
        Invoke-AdsecLdapSearch -BaseDN $root -Scope OneLevel -Filter '(|(cn=Users)(cn=Computers)(cn=Managed Service Accounts))' -Attributes 'nTSecurityDescriptor' -SecurityDescriptor
    )
    foreach ($container in $containers) {
        if ($null -eq $container) { continue }
        $descriptor = if ($container.nTSecurityDescriptor) { Get-AdsecSecurityDescriptor -Bytes ([byte[]]$container.nTSecurityDescriptor) }
        [pscustomobject]@{ DistinguishedName = $container.DistinguishedName; IsDomainRoot = $container.DistinguishedName -eq $root; Descriptor = $descriptor }
    }
}

function Get-AdsecTier0Object {
    <#
    .SYNOPSIS
    Returns the Tier 0 objects whose permissions matter: the privileged groups themselves and their
    members (users, computers, groups, managed service accounts), plus the built-in Administrator and
    krbtgt. Each has Sid, Name, DistinguishedName and ObjectClass.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Privileged
    )

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($group in $Privileged.Groups) {
        if ($group.DistinguishedName -and $seen.Add([string]$group.DistinguishedName)) {
            [pscustomobject]@{ Sid = $group.Sid; Name = $group.Name; DistinguishedName = $group.DistinguishedName; ObjectClass = if ($group.Sid -match '-(500|502)$') { 'user' } else { 'group' } }
        }
    }
    foreach ($member in $Privileged.Members) {
        if ($member.ObjectClass -eq 'foreignSecurityPrincipal' -or -not $member.DistinguishedName) { continue }
        if ($seen.Add([string]$member.DistinguishedName)) {
            [pscustomobject]@{ Sid = $member.Sid; Name = $member.Name; DistinguishedName = $member.DistinguishedName; ObjectClass = $member.ObjectClass }
        }
    }
}

function New-AdsecPrincipalRow {
    <#
    .SYNOPSIS
    Builds a result row for a principal found by Get-AdsecControlPrincipal: the leading columns given,
    then Principal and Rights (and Applies to, with -AppliesTo). Exclusions match the principal's SID or
    name, or any identifier given in -Id (such as the object's distinguished name).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Grant,

        [System.Collections.IDictionary] $Before = [ordered]@{},

        [string[]] $Id = @(),

        [switch] $AppliesTo
    )

    $name = Resolve-AdsecSid -Sid $Grant.Sid
    $row = [ordered]@{ _Ids = @(@($Grant.Sid, $name) + $Id) }
    foreach ($key in $Before.Keys) { $row[$key] = $Before[$key] }
    $row['Principal'] = Get-AdsecPrincipalLabel -Sid $Grant.Sid
    $row['Rights'] = @($Grant.Rights) -join ', '
    if ($AppliesTo) { $row['Applies to'] = @($Grant.AppliesTo) -join ', ' }
    return [pscustomobject]$row
}
function Get-AdsecCriticalGpoLink {
    <#
    .SYNOPSIS
    Returns the GPOs linked to the domain root or to the Domain Controllers OU, as a hashtable from the
    GPO's GUID (lower case, with braces) to where it is linked.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $links = @{}
    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $links }
    $targets = [ordered]@{ $context.DefaultNamingContext = 'Domain'; "OU=Domain Controllers,$($context.DefaultNamingContext)" = 'Domain Controllers OU' }
    foreach ($dn in $targets.Keys) {
        $entry = Get-AdsecObjectByDn -DistinguishedName $dn -Attributes 'gPLink'
        if (-not $entry -or -not $entry.gPLink) { continue }
        foreach ($match in [regex]::Matches([string]$entry.gPLink, 'cn=(\{[0-9a-fA-F-]+\})', 'IgnoreCase')) {
            $guid = $match.Groups[1].Value.ToLowerInvariant()
            $links[$guid] = if ($links.ContainsKey($guid)) { "$($links[$guid]), $($targets[$dn])" } else { $targets[$dn] }
        }
    }
    return $links
}

function Get-AdsecDcGpoOrder {
    <#
    .SYNOPSIS
    Returns the GPOs that apply to the Domain Controllers OU through links on the domain and on that OU,
    highest precedence first, each with Guid (lower case, with braces), Scope, Enforced and
    ComputerDisabled (the GPO's computer settings are turned off).

    .DESCRIPTION
    Follows Group Policy precedence: enforced links on the domain, then enforced links on the Domain
    Controllers OU, then the OU's other links, then the domain's other links (left out when the OU blocks
    inheritance). Within one container, the last link in gPLink is link order 1, the highest. Disabled
    links are left out. Site links are not read. $null when the links cannot be read.
    #>
    [CmdletBinding()]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }
    $root = $context.DefaultNamingContext
    $domain = Get-AdsecObjectByDn -DistinguishedName $root -Attributes 'gPLink'
    $ou = Get-AdsecObjectByDn -DistinguishedName "OU=Domain Controllers,$root" -Attributes 'gPLink', 'gPOptions'
    if ($null -eq $domain -or $null -eq $ou) { return $null }
    $parse = {
        param($entry, $scope)
        $links = foreach ($match in [regex]::Matches([string]$entry.gPLink, '\[LDAP://cn=(\{[0-9a-fA-F-]+\})[^;\]]*;(\d+)\]', 'IgnoreCase')) {
            $flags = [int]$match.Groups[2].Value
            if ($flags -band 1) { continue }
            [pscustomobject]@{ Guid = $match.Groups[1].Value.ToLowerInvariant(); Scope = $scope; Enforced = [bool]($flags -band 2) }
        }
        $links = @($links)
        [array]::Reverse($links)
        $links
    }
    $domainLinks = @($parse.Invoke($domain, 'Domain'))
    $ouLinks = @($parse.Invoke($ou, 'Domain Controllers OU'))
    $blocked = ([int]("$($ou.gPOptions)" -as [int]) -band 1) -eq 1
    $ordered = @(
        $domainLinks | Where-Object Enforced
        $ouLinks | Where-Object Enforced
        $ouLinks | Where-Object { -not $_.Enforced }
        if (-not $blocked) { $domainLinks | Where-Object { -not $_.Enforced } }
    )
    $policies = "CN=Policies,CN=System,$root"
    foreach ($link in $ordered) {
        $gpo = Get-AdsecObjectByDn -DistinguishedName "CN=$($link.Guid),$policies" -Attributes 'flags'
        $link | Add-Member -NotePropertyName ComputerDisabled -NotePropertyValue ([bool]($gpo -and (([int]("$($gpo.flags)" -as [int])) -band 2))) -Force
        $link
    }
}
