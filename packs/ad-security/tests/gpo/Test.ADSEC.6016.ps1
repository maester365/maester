function Test-MtAdsecLogonScriptPermission {
    <#
    .SYNOPSIS
    Lists logon scripts set on user accounts (scriptPath) that principals outside Tier 0 can change, and NETLOGON folder permissions or ownership outside Tier 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6016',
        Title        = 'Users'' logon scripts should be changeable only by Tier 0 principals',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1037.003', 'T1222.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads NETLOGON over SMB, which needs Windows.'
        return $null
    }
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $netlogon = "\\$($context.Server)\NETLOGON"
    $users = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext `
            -Filter '(&(objectCategory=person)(objectClass=user)(scriptPath=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))' -Attributes 'sAMAccountName', 'scriptPath', 'objectSid')
    $tier0 = @{}
    foreach ($account in @(Get-AdsecTier0Account -Attributes 'sAMAccountName')) { if ($account.Sid) { $tier0[[string]$account.Sid] = $true } }
    $byPath = [ordered]@{}
    foreach ($user in $users) {
        $script = ([string]$user.scriptPath).Trim().Trim('"')
        if (-not $script) { continue }
        # A logon script path is relative to NETLOGON unless it is a UNC path; its first word is the file.
        $file = ($script -split '\s+', 2)[0]
        $path = if ($file -match '^\\\\') { $file } else { Join-Path $netlogon $file.TrimStart('\') }
        if (-not $byPath.Contains($path)) { $byPath[$path] = [pscustomobject]@{ Users = [System.Collections.Generic.List[string]]::new(); Tier0 = [System.Collections.Generic.List[string]]::new() } }
        $byPath[$path].Users.Add([string]$user.sAMAccountName)
        $sid = ConvertTo-AdsecSid -Value $user.objectSid
        if ($sid -and $tier0.ContainsKey([string]$sid)) { $byPath[$path].Tier0.Add([string]$user.sAMAccountName) }
    }
    $pathCache = @{}
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $rows = @(
        # The NETLOGON folder itself: whoever controls it can replace any script in it.
        $rootAcl = try { Get-Acl -LiteralPath $netlogon -ErrorAction Stop } catch { $unchecked.Add("$netlogon ($($_.Exception.Message))"); $null }
        if ($rootAcl) {
            $found = ConvertFrom-AdsecFileAcl -Acl $rootAcl -Privileged $privileged
            foreach ($sid in $found.Keys) {
                $rights = @($found[$sid] | Where-Object { $_ -in 'Full control', 'Create files', 'Change permissions', 'Take ownership', 'Owner' })
                if ($rights.Count -eq 0) { continue }
                [pscustomobject]@{
                    _Ids            = @($netlogon, $sid, (Resolve-AdsecSid -Sid $sid))
                    Script          = '(NETLOGON folder)'
                    Users           = $null
                    'Tier 0 users'  = $null
                    Principal       = Get-AdsecPrincipalLabel -Sid $sid
                    Problem         = "Can change it: $($rights -join ', ')"
                }
            }
        }
        foreach ($path in $byPath.Keys) {
            if (-not $pathCache.ContainsKey($path)) { $pathCache[$path] = Get-AdsecPathWriter -Path $path -Privileged $privileged }
            $check = $pathCache[$path]
            if ($null -eq $forestDomains) { $forestDomains = @(Get-AdsecForestDnsName) }
            $foreign = Get-AdsecForeignHost -Path $path -ForestDomain $forestDomains
            if ($check.Status -eq 'Unreachable' -and -not $foreign) { $unchecked.Add("$path ($($check.Error))"); continue }
            $found = @(
                if ($foreign) { [pscustomobject]@{ Sid = $null; Principal = "Administrators of $foreign"; Problem = 'The server is outside this forest' } }
                if ($check.Status -eq 'HostNotFound') {
                    [pscustomobject]@{ Sid = $null; Principal = 'Anyone who can register the name'; Problem = 'The server name does not resolve' }
                } elseif ($check.Status -eq 'Read') {
                    foreach ($writer in $check.Writers) { [pscustomobject]@{ Sid = $writer.Sid; Principal = (Get-AdsecPrincipalLabel -Sid $writer.Sid); Problem = "Can change it: $($writer.Rights -join ', ')" } }
                }
            )
            foreach ($item in $found) {
                [pscustomobject]@{
                    _Ids           = @($path) + @(if ($item.Sid) { $item.Sid; Resolve-AdsecSid -Sid $item.Sid })
                    Script         = $path
                    Users          = Format-AdsecList -Value $byPath[$path].Users -Max 5
                    'Tier 0 users' = Format-AdsecList -Value $byPath[$path].Tier0 -Max 5
                    Principal      = $item.Principal
                    Problem        = $item.Problem
                }
            }
        }
    )
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6016' -Rows $rows -Unchecked $unchecked `
        -NothingFound 'No logon script that could be checked can be changed outside Tier 0' `
        -PassSummary "Well done. None of the $($byPath.Count) logon script(s) set on $($users.Count) enabled user(s), nor the NETLOGON folder, can be changed by principals outside Tier 0." `
        -FailSummary '{0} problem(s) found with users'' logon scripts: whoever can change a script runs code as every user who has it, each time they sign in.')
}
