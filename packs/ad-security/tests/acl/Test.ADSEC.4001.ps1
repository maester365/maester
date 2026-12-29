function Test-MtAdsecUnexpectedReplicationRights {
    <#
    .SYNOPSIS
    Checks that only the expected principals can replicate secrets from the domain (DCSync).
    #>
    [MaesterTest(
        Id           = 'ADSEC.4001',
        Title        = 'Only domain controllers and administrators should hold directory replication rights',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003.006'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:domainDNS:ReadControl'),
        Tag          = ('ADSEC', 'Permissions', 'DCSync')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Active Directory data could not be read.'
        return $null
    }

    $descriptor = Get-AdsecSecurityDescriptor -DistinguishedName $context.DefaultNamingContext
    if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) {
        Add-MtTestResultDetail -Investigate -Result "The permissions of the domain object $($context.DefaultNamingContext) could not be read, so replication rights could not be checked."
        return $null
    }

    # Control access rights from Microsoft's list of extended rights.
    $rights = [ordered]@{
        'Get-Changes'                 = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2'
        'Get-Changes-All'             = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
        'Get-Changes-In-Filtered-Set' = [guid]'89e95b76-444d-4c62-991a-0facbeda640c'
    }

    $domainSid = $context.DomainSid.Value
    $expected = [System.Collections.Generic.HashSet[string]]::new([string[]]@(
            'S-1-5-9', 'S-1-5-18', 'S-1-5-32-544', "$domainSid-512", "$domainSid-516"))
    $rootSid = if ($context.RootDomainSid) { $context.RootDomainSid.Value } else { $null }
    # Read-only domain controllers (-521, -498) are not expected: by default they hold Get-Changes only.
    if ($rootSid) { [void]$expected.Add("$rootSid-519") }

    # Which of the rights each principal holds.
    $held = @{}
    foreach ($ace in $descriptor.Aces) {
        foreach ($name in $rights.Keys) {
            if (Test-AdsecAceGrantsRight -Ace $ace -Right ControlAccess -ObjectType $rights[$name]) {
                $key = $ace.Sid.Value
                if (-not $held.ContainsKey($key)) { $held[$key] = [System.Collections.Generic.SortedSet[string]]::new() }
                [void]$held[$key].Add($name)
            }
        }
    }

    $exclusions = Get-AdsecExclusion -TestId 'ADSEC.4001'
    $unresolvedRoot = $false
    $found = @(foreach ($sid in $held.Keys) {
            $set = $held[$sid]
            # Reading secrets needs Get-Changes-All or Get-Changes-In-Filtered-Set; Get-Changes alone does not.
            if (-not ($set.Contains('Get-Changes-All') -or $set.Contains('Get-Changes-In-Filtered-Set'))) { continue }
            if ($expected.Contains($sid)) { continue }
            if (-not $rootSid -and $sid -match '-519$') { $unresolvedRoot = $true; continue }
            $sid
        })
    # Accounts with a service principal name must not hold these rights: their tickets can be requested and cracked.
    $withSpn = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in Get-AdsecObjectBySid -Sid $found -Attributes 'servicePrincipalName', 'objectClass') {
        if ((Get-AdsecObjectClass -Entry $entry) -in 'user', 'inetOrgPerson' -and @($entry.servicePrincipalName | Where-Object { $_ }).Count -gt 0) {
            $entrySid = ConvertTo-AdsecSid -Value $entry.objectSid
            if ($entrySid) { [void]$withSpn.Add($entrySid.Value) }
        }
    }
    $rows = foreach ($sid in $found) {
        $name = Resolve-AdsecSid -Sid $sid
        if (Test-AdsecExcluded -Exclusion $exclusions -Identifier $sid, $name) { continue }
        [pscustomobject]@{
            Principal = if ($name -eq $sid) { 'Unresolved (possibly a deleted account)' } else { $name }
            SID       = $sid
            Rights    = @($held[$sid]) -join ', '
            'Has SPN' = if ($withSpn.Contains($sid)) { 'Yes' } else { 'No' }
        }
    }
    $rows = @($rows | Sort-Object Principal)
    $spnCount = @($rows | Where-Object { $_.'Has SPN' -eq 'Yes' }).Count

    $passed = $rows.Count -eq 0
    $summary = if ($passed) {
        'Well done. Only the expected principals can replicate secrets from the domain.'
    } else {
        "$($rows.Count) principal(s) beyond domain controllers and administrators can replicate password data from the domain (DCSync)."
    }
    if ($spnCount -gt 0) {
        $summary += "`n`n$spnCount of them are user accounts with a service principal name: anyone can request their service tickets and try to crack the password, so remove their rights first."
    }
    if ($unresolvedRoot) {
        $summary += "`n`nThe forest root domain's SID could not be found, so grants to Enterprise Admins and Enterprise Read-only Domain Controllers were treated as expected."
    }
    Add-MtTestResultDetail -Result (Format-AdsecResult -Summary $summary -Rows $rows)
    return $passed
}
