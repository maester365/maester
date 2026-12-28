function Test-MtAdsecGpoRightsAssignment {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that Group Policy grants user rights equivalent to control of the computers it applies to.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6005',
        Title        = 'Group Policy should not grant powerful user rights outside Tier 0',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001', 'T1134'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy objects could be read from the domain, so this could not be checked.') }
    $critical = Get-AdsecCriticalGpoLink
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $rightNames = [ordered]@{
        SeTcbPrivilege                  = 'Act as part of the operating system'
        SeCreateTokenPrivilege          = 'Create a token object'
        SeDebugPrivilege                = 'Debug programs'
        SeLoadDriverPrivilege           = 'Load and unload device drivers'
        SeBackupPrivilege               = 'Back up files and directories'
        SeRestorePrivilege              = 'Restore files and directories'
        SeTakeOwnershipPrivilege        = 'Take ownership of files or other objects'
        SeManageVolumePrivilege         = 'Perform volume maintenance tasks'
        SeSecurityPrivilege             = 'Manage auditing and security log'
        SeRelabelPrivilege              = 'Modify an object label'
        SeTrustedCredManAccessPrivilege = 'Access Credential Manager as a trusted caller'
        SeImpersonatePrivilege          = 'Impersonate a client after authentication'
        SeAssignPrimaryTokenPrivilege   = 'Replace a process level token'
        SeEnableDelegationPrivilege     = 'Enable computer and user accounts to be trusted for delegation'
        SeSyncAgentPrivilege            = 'Synchronize directory service data'
    }
    # Service identities hold some of these rights by default; they cannot sign in.
    $serviceSids = 'S-1-5-6', 'S-1-5-18', 'S-1-5-19', 'S-1-5-20', 'S-1-5-32-568'
    # Per-service SIDs (NT SERVICE\*, IIS app pools and the like) are allowed on member servers, but not on domain controllers.
    $perServicePattern = '^S-1-5-(80|82|90|96)-'
    # Rights the CIS benchmark says no one should hold: listed for any principal, Tier 0 included (SYSTEM holds them anyway).
    $noOneRights = 'SeTcbPrivilege', 'SeCreateTokenPrivilege', 'SeTrustedCredManAccessPrivilege', 'SeRelabelPrivilege', 'SeSyncAgentPrivilege'
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "GptTmpl.inf: $($_.Exception.Message)"
            continue
        }
        if ($null -eq $ini -or $null -eq $ini['Privilege Rights']) { continue }
        $grants = $ini['Privilege Rights']
        foreach ($right in $rightNames.Keys) {
            if (-not $grants.ContainsKey($right) -or -not $grants[$right]) { continue }
            foreach ($member in ([string]$grants[$right] -split ',')) {
                $member = $member.Trim()
                if (-not $member) { continue }
                if ($member.StartsWith('*')) {
                    $sid = $member.Substring(1)
                    $perService = $sid -match $perServicePattern
                    if ($right -in $noOneRights) {
                        if ($sid -eq 'S-1-5-18') { continue }
                    } elseif ($sid -in $serviceSids -or ($perService -and -not $critical.ContainsKey($policy.Guid.ToLowerInvariant())) -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee)) { continue }
                    if ($perService) {
                        # Per-service SIDs are not in the directory: only a computer that has the service can name it.
                        $name = try { ([System.Security.Principal.SecurityIdentifier]$sid).Translate([System.Security.Principal.NTAccount]).Value } catch { $null }
                        $principal = if ($name) { "$name ($sid, a per-service SID)" } else { "$sid (a per-service SID; its service could not be named from this computer)" }
                    } else {
                        $principal = Get-AdsecPrincipalLabel -Sid $sid
                    }
                    $ids = @($sid, (Resolve-AdsecSid -Sid $sid))
                } else {
                    $principal = "$member (a name, not a SID)"
                    $ids = @($member)
                }
                [pscustomobject]@{
                    _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName) + $ids
                    GPO         = $policy.DisplayName
                    'Linked to' = $critical[$policy.Guid.ToLowerInvariant()]
                    Right       = "$($rightNames[$right]) ($right)"
                    Principal   = $principal
                }
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6005' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read grants powerful user rights outside Tier 0, or rights that no one should hold' `
        -PassSummary 'Well done. No Group Policy object grants powerful user rights to principals outside Tier 0.' `
        -FailSummary '{0} grant(s) in Group Policy give powerful user rights to principals outside Tier 0, or rights that no one should hold.')
}
