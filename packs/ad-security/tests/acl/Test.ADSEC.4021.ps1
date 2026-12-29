function Test-MtAdsecUnresolvedSid {
    <#
    .SYNOPSIS
    Lists SIDs in the owner and permissions of the domain, its OUs and its GPOs that belong to deleted accounts or to domains no longer trusted, and foreign security principals of domains no longer trusted.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4021',
        Title        = 'Permissions should not name accounts that no longer exist',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'access-control',
        ResourceType = 'Permission',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $root = $context.DefaultNamingContext
    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value } else { '' }
    if (-not $domainSid) { return (Complete-AdsecInvestigate -Reason 'The SID of the domain could not be read.') }
    # Domains whose SIDs can be expected: this domain, the forest root, and every domain with a trust object.
    $known = @{ $domainSid = $context.Domain }
    if ($context.RootDomainSid) { $known[$context.RootDomainSid.Value] = $context.Forest }
    try {
        foreach ($trust in Invoke-AdsecLdapSearch -BaseDN "CN=System,$root" -Scope OneLevel -Filter '(objectClass=trustedDomain)' -Attributes 'trustPartner', 'securityIdentifier') {
            $trustSid = ConvertTo-AdsecSid -Value $trust.securityIdentifier
            if ($trustSid) { $known[$trustSid.Value] = [string]$trust.trustPartner }
        }
        $objects = @(
            Invoke-AdsecLdapSearch -BaseDN $root -Scope Base -Filter '(objectClass=*)' -Attributes 'name', 'nTSecurityDescriptor' -SecurityDescriptor
            Invoke-AdsecLdapSearch -BaseDN $root -Filter '(objectClass=organizationalUnit)' -Attributes 'name', 'nTSecurityDescriptor' -SecurityDescriptor
            Invoke-AdsecLdapSearch -BaseDN "CN=Policies,CN=System,$root" -Scope OneLevel -Filter '(objectClass=groupPolicyContainer)' -Attributes 'displayName', 'nTSecurityDescriptor' -SecurityDescriptor
        )
    } catch {
        return (Complete-AdsecInvestigate -Reason "The permissions of the domain, its OUs and GPOs could not be read: $($_.Exception.Message)")
    }
    $found = @{}
    function Push-Unresolved([string] $Sid, [string] $Problem, [string] $Where, [string] $How) {
        if (-not $found.ContainsKey($Sid)) {
            $found[$Sid] = [pscustomobject]@{
                Problem = $Problem
                Where   = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                How     = [System.Collections.Generic.SortedSet[string]]::new()
            }
        }
        [void]$found[$Sid].Where.Add($Where)
        [void]$found[$Sid].How.Add($How)
    }
    # Returns why a domain SID cannot be resolved, or nothing when it resolves or cannot be checked from here.
    $verdicts = @{}
    function Get-SidProblem([string] $Sid) {
        if ($Sid -notlike 'S-1-5-21-*') { return }
        if ($verdicts.ContainsKey($Sid)) { return $verdicts[$Sid] }
        $sidDomain = $Sid -replace '-\d+$', ''
        $verdict = if ($sidDomain -eq $domainSid) {
            if ((Resolve-AdsecSid -Sid $Sid) -eq $Sid) { 'Account not found in this domain (deleted)' }
        } elseif (-not $known.ContainsKey($sidDomain)) { 'Domain not trusted' }
        $verdicts[$Sid] = $verdict
        return $verdict
    }
    $read = 0
    foreach ($object in $objects) {
        if ($null -eq $object.nTSecurityDescriptor) { continue }
        $read++
        $label = if ($object.displayName) { "GPO $($object.displayName)" } elseif ($object.DistinguishedName -eq $root) { "Domain $($context.Domain)" } else { "OU $(Get-AdsecDnLabel -DistinguishedName $object.DistinguishedName)" }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$object.nTSecurityDescriptor)
        if ($descriptor.Owner) {
            $problem = Get-SidProblem -Sid $descriptor.Owner.ToString()
            if ($problem) { Push-Unresolved -Sid $descriptor.Owner.ToString() -Problem $problem -Where $label -How 'Owner' }
        }
        foreach ($ace in $descriptor.Aces) {
            # Inherited entries are reported where they are set.
            if ($ace.IsInherited) { continue }
            $sid = $ace.Sid.ToString()
            $problem = Get-SidProblem -Sid $sid
            if ($problem) { Push-Unresolved -Sid $sid -Problem $problem -Where $label -How 'Permission' }
        }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain, its OUs and GPOs could not be read.') }
    # Foreign security principals stand for accounts of other domains; one from a domain no longer trusted grants nothing.
    $foreign = @(try { Invoke-AdsecLdapSearch -BaseDN "CN=ForeignSecurityPrincipals,$root" -Scope OneLevel -Filter '(objectClass=foreignSecurityPrincipal)' -Attributes 'cn', 'memberOf' } catch { })
    foreach ($principal in $foreign) {
        $sid = [string]$principal.cn
        if ($sid -notlike 'S-1-5-21-*' -or $known.ContainsKey(($sid -replace '-\d+$', ''))) { continue }
        $groups = @($principal.memberOf | Where-Object { $_ })
        $where = if ($groups.Count -gt 0) { $groups | ForEach-Object { "Group $(Get-AdsecDnLabel -DistinguishedName $_)" } } else { 'ForeignSecurityPrincipals (no group)' }
        foreach ($item in @($where)) { Push-Unresolved -Sid $sid -Problem 'Foreign security principal of a domain not trusted' -Where $item -How 'Group membership' }
    }
    $rows = foreach ($sid in $found.Keys) {
        [pscustomobject]@{
            _Ids       = @($sid)
            SID        = $sid
            Problem    = $found[$sid].Problem
            'Found in' = $found[$sid].Where.Count
            Examples   = Format-AdsecList -Value @($found[$sid].Where) -Max 3
            As         = @($found[$sid].How) -join ', '
        }
    }
    $note = if ($read -lt $objects.Count) { "The permissions of $($objects.Count - $read) of the $($objects.Count) object(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4021' -Rows $rows -Note $note `
        -PassSummary "Well done. Every SID in the permissions of the domain, its OUs and GPOs ($read object(s)) belongs to an existing account or a trusted domain." `
        -FailSummary '{0} SID(s) in permissions or group memberships belong to deleted accounts or to domains no longer trusted.')
}
