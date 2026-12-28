function Test-MtAdsecGpoBroadLocalGroup {
    <#
    .SYNOPSIS
    Lists Restricted Groups and Group Policy Preferences settings that put Everyone, Authenticated Users, Domain Users or similar groups into the local Administrators or Remote Desktop Users group.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6013',
        Title        = 'Group Policy should not add everyone to local Administrators or Remote Desktop Users',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001', 'T1078.002'),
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
    $targets = @{ 'S-1-5-32-544' = 'Administrators'; 'S-1-5-32-555' = 'Remote Desktop Users' }
    $broadSids = @{
        'S-1-1-0' = 'Everyone'; 'S-1-5-11' = 'Authenticated Users'; 'S-1-5-7' = 'Anonymous Logon'; 'S-1-5-4' = 'Interactive'
        'S-1-5-32-545' = 'Users'; 'S-1-5-32-546' = 'Guests'
    }
    $broadRids = @{ '513' = 'Domain Users'; '514' = 'Domain Guests'; '515' = 'Domain Computers' }
    $broadNames = 'Everyone', 'Authenticated Users', 'Anonymous Logon', 'Interactive', 'Users', 'Guests', 'Domain Users', 'Domain Guests', 'Domain Computers'
    function Get-BroadLabel([string] $Sid, [string] $Name) {
        if ($Sid) {
            $Sid = $Sid.TrimStart('*')
            if ($broadSids.ContainsKey($Sid)) { return $broadSids[$Sid] }
            if ($Sid -match '^S-1-5-21-\d+-\d+-\d+-(\d+)$' -and $broadRids.ContainsKey($Matches[1])) { return (Get-AdsecPrincipalLabel -Sid $Sid) }
            if ($Sid -match '^S-1-') { return $null }
        }
        $short = ([string]$Name -split '\\')[-1].Trim()
        if ($short -in $broadNames) { return $Name }
        return $null
    }
    function Get-TargetLabel([string] $Sid, [string] $Name) {
        if ($Sid) {
            $Sid = $Sid.TrimStart('*')
            if ($targets.ContainsKey($Sid)) { return $targets[$Sid] }
            if ($Sid -match '^S-1-') { return $null }
        }
        $short = (([string]$Name -split '\\')[-1] -replace '\s*\(built-in\)$', '').Trim()
        if ($short -in $targets.Values) { return $short }
        return $null
    }
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        $found = [System.Collections.Generic.List[object]]::new()
        try {
            # Restricted Groups: "<group>__Members = <members>" and "<member>__Memberof = <groups>".
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
            if ($ini -and $ini['Group Membership']) {
                foreach ($key in @($ini['Group Membership'].Keys)) {
                    $values = @(([string]$ini['Group Membership'][$key]) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    if ($key -match '^(.+)__Members$') {
                        $group = $Matches[1]
                        $target = Get-TargetLabel -Sid $(if ($group.StartsWith('*')) { $group }) -Name $group
                        if (-not $target) { continue }
                        foreach ($value in $values) {
                            $label = Get-BroadLabel -Sid $(if ($value.StartsWith('*')) { $value }) -Name $value
                            if ($label) { $found.Add([pscustomobject]@{ Group = $target; Member = $label; Source = 'Restricted Groups (Members)' }) }
                        }
                    } elseif ($key -match '^(.+)__Memberof$') {
                        $member = $Matches[1]
                        $label = Get-BroadLabel -Sid $(if ($member.StartsWith('*')) { $member }) -Name $member
                        if (-not $label) { continue }
                        foreach ($value in $values) {
                            $target = Get-TargetLabel -Sid $(if ($value.StartsWith('*')) { $value }) -Name $value
                            if ($target) { $found.Add([pscustomobject]@{ Group = $target; Member = $label; Source = 'Restricted Groups (Member of)' }) }
                        }
                    }
                }
            }
            # Group Policy Preferences: Local Users and Groups.
            foreach ($item in @(Get-AdsecGpoPreferenceItem -Policy $policy -File 'Groups\Groups.xml' -Element 'Group')) {
                $properties = $item.Properties
                if ($null -eq $properties) { continue }
                $target = Get-TargetLabel -Sid $properties.GetAttribute('groupSid') -Name $properties.GetAttribute('groupName')
                if (-not $target) { continue }
                foreach ($member in @($properties.SelectNodes('Members/Member'))) {
                    if ($member.GetAttribute('action') -eq 'REMOVE') { continue }
                    $label = Get-BroadLabel -Sid $member.GetAttribute('sid') -Name $member.GetAttribute('name')
                    if ($label) { $found.Add([pscustomobject]@{ Group = $target; Member = $label; Source = "Group Policy Preferences ($($item.Scope))" }) }
                }
            }
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message $_.Exception.Message
            continue
        }
        foreach ($entry in $found) {
            [pscustomobject]@{
                _Ids          = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $entry.Member)
                GPO           = $policy.DisplayName
                'Linked to'   = $critical[$policy.Guid.ToLowerInvariant()]
                'Local group' = $entry.Group
                Member        = $entry.Member
                'Set through' = $entry.Source
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6013' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read puts a broad group into local Administrators or Remote Desktop Users' `
        -PassSummary 'Well done. No Group Policy object puts a broad group into the local Administrators or Remote Desktop Users group.' `
        -FailSummary '{0} Group Policy setting(s) put a group that includes every user into local Administrators or Remote Desktop Users.')
}
