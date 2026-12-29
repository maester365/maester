function Test-MtAdsecSysvolReplicationControl {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that own or can change the DFS Replication objects that define how SYSVOL is replicated, including each domain controller's SYSVOL subscription.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4026',
        Title        = 'Only Tier 0 principals should control the SYSVOL replication settings',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001', 'T1222.001'),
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

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $root = $context.DefaultNamingContext
    $group = "CN=Domain System Volume,CN=DFSR-GlobalSettings,CN=System,$root"
    $attributes = 'name', 'objectClass', 'nTSecurityDescriptor'
    $objects = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $group -Filter '(objectClass=*)' -Attributes $attributes -SecurityDescriptor) { if ($entry) { $objects.Add($entry) } }
    } catch { }
    if ($objects.Count -eq 0) {
        $frs = @(try { Invoke-AdsecLdapSearch -BaseDN "CN=Domain System Volume (SYSVOL share),CN=File Replication Service,CN=System,$root" -Scope Base -Filter '(objectClass=*)' -Attributes 'name' } catch { $null }) | Where-Object { $_ }
        if ($frs.Count -gt 0) { return (Complete-AdsecCheck -TestId 'ADSEC.4026' -Rows @() -PassSummary 'SYSVOL is replicated by FRS, not DFS Replication.' -FailSummary 'Not applicable.') }
        return (Complete-AdsecInvestigate -Reason "The SYSVOL replication group ($group) could not be read.")
    }
    $unchecked = [System.Collections.Generic.List[string]]::new()
    foreach ($dc in Get-AdsecDomainController) {
        $base = "CN=Domain System Volume,CN=DFSR-LocalSettings,$($dc.DistinguishedName)"
        try {
            foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $base -Filter '(objectClass=*)' -Attributes $attributes -SecurityDescriptor) { if ($entry) { $objects.Add($entry) } }
        } catch { $unchecked.Add([string]$dc.dNSHostName) }
    }
    $rights = @{ Property = @('msDFSR-RootPath', 'msDFSR-StagingPath', 'msDFSR-Enabled', 'msDFSR-ReadOnly', 'msDFSR-MemberReference', 'msDFSR-ComputerReference', 'fromServer'); ExtendedRight = @()
        ChildClass = @('msDFSR-Member', 'msDFSR-Subscription', 'msDFSR-Subscriber', 'msDFSR-ContentSet', 'msDFSR-Connection') }
    $holders = @{}
    $read = 0
    foreach ($object in $objects) {
        if ($null -eq $object.nTSecurityDescriptor) { continue }
        $read++
        $label = Get-AdsecDnLabel ([string]$object.DistinguishedName)
        if ([string]$object.DistinguishedName -match 'CN=DFSR-LocalSettings,CN=([^,]+)') { $label = "$label ($($Matches[1]))" }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$object.nTSecurityDescriptor)
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $rights) {
            $granted = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($granted.Count -eq 0) { continue }
            if (-not $holders.ContainsKey($grant.Sid)) {
                $holders[$grant.Sid] = [pscustomobject]@{
                    Objects = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    Rights  = [System.Collections.Generic.SortedSet[string]]::new()
                }
            }
            [void]$holders[$grant.Sid].Objects.Add($label)
            foreach ($right in $granted) { [void]$holders[$grant.Sid].Rights.Add($right) }
        }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the SYSVOL replication objects could not be read.') }
    $rows = foreach ($sid in $holders.Keys) {
        [pscustomobject]@{
            _Ids      = @($sid, (Resolve-AdsecSid -Sid $sid))
            Principal = Get-AdsecPrincipalLabel -Sid $sid
            Objects   = $holders[$sid].Objects.Count
            Examples  = Format-AdsecList -Value @($holders[$sid].Objects) -Max 3
            Rights    = @($holders[$sid].Rights) -join ', '
        }
    }
    $note = if ($unchecked.Count -gt 0) { "The SYSVOL subscriptions of $($unchecked.Count) domain controller(s) could not be read: $($unchecked -join ', ')." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4026' -Rows $rows -Note $note `
        -PassSummary "Well done. Only Tier 0 principals can change the $read SYSVOL replication object(s)." `
        -FailSummary '{0} principal(s) outside Tier 0 can change how SYSVOL is replicated, and so what Group Policy and logon scripts domain controllers serve.')
}
