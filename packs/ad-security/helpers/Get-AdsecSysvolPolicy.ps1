function Get-AdsecSysvolPolicy {
    <#
    .SYNOPSIS
    Lists the Group Policy objects of the connected domain with the SYSVOL folder of each, and whether it
    can be read from this machine.

    .DESCRIPTION
    GPOs come from LDAP (groupPolicyContainer objects); their files are read over SMB. Each GPO's folder is
    tried first on the connected domain controller (so files and directory data come from the same DC,
    over the session Connect-AdsecLdap opened), then at gPCFileSysPath as stored, which names the domain.

    Each result has DisplayName, DistinguishedName, Guid, FileSysPath (the folder that could be read, or
    the first one tried), Readable, and ReadError (why it could not be read). SMB reading is only tried on
    Windows.
    #>
    [CmdletBinding()]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }

    $policies = Invoke-AdsecLdapSearch -BaseDN "CN=Policies,CN=System,$($context.DefaultNamingContext)" -Scope OneLevel `
        -Filter '(objectClass=groupPolicyContainer)' -Attributes 'displayName', 'cn', 'gPCFileSysPath'

    foreach ($policy in $policies) {
        $stored = [string]$policy.gPCFileSysPath
        $candidates = @(
            if ($stored -match '^\\\\[^\\]+\\' -and $context.Server) { $stored -replace '^\\\\[^\\]+\\', "\\$($context.Server)\" }
            $stored
        ) | Where-Object { $_ } | Select-Object -Unique

        $readablePath = $null
        $errors = [System.Collections.Generic.List[string]]::new()
        if (-not $IsWindows) {
            $errors.Add('SYSVOL is read over SMB, which needs Windows.')
        } elseif (@($candidates).Count -eq 0) {
            $errors.Add('The GPO has no gPCFileSysPath.')
        } else {
            foreach ($candidate in $candidates) {
                try {
                    $item = Get-Item -LiteralPath $candidate -Force -ErrorAction Stop
                    if ($item.PSIsContainer) { $readablePath = $candidate; break }
                    $errors.Add("${candidate}: not a folder")
                } catch {
                    $errors.Add("${candidate}: $($_.Exception.Message)")
                }
            }
        }

        [pscustomobject]@{
            DisplayName       = [string]$policy.displayName
            DistinguishedName = $policy.DistinguishedName
            Guid              = [string]$policy.cn
            FileSysPath       = if ($readablePath) { $readablePath } else { @($candidates)[0] }
            Readable          = [bool]$readablePath
            ReadError         = if ($readablePath) { $null } else { $errors -join ' | ' }
        }
    }
}

function Get-AdsecIniContent {
    <#
    .SYNOPSIS
    Parses an INI-style policy file (GptTmpl.inf and similar) into a hashtable of sections, each a
    hashtable of key to value. Keys and section names keep their case but compare without it.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    $result = @{}
    $section = $null
    foreach ($line in (Get-Content -LiteralPath $Path -ErrorAction Stop)) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed.StartsWith(';')) { continue }
        if ($trimmed -match '^\[(.+)\]$') {
            $section = $Matches[1]
            if (-not $result.ContainsKey($section)) { $result[$section] = @{} }
            continue
        }
        if ($null -eq $section) { continue }
        $split = $trimmed.IndexOf('=')
        if ($split -lt 0) { $result[$section][$trimmed] = $null; continue }
        $result[$section][$trimmed.Substring(0, $split).Trim()] = $trimmed.Substring($split + 1).Trim()
    }
    return $result
}

function Format-AdsecSysvolProblem {
    <#
    .SYNOPSIS
    Explains, in markdown, why Group Policy objects could not be read from SYSVOL: the GPOs affected, the
    first error, and how the pack's SYSVOL session was opened.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object[]] $Unreadable
    )

    $context = Get-AdsecLdapContext
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("$(@($Unreadable).Count) GPO(s) could not be read from SYSVOL: $((@($Unreadable) | ForEach-Object DisplayName) -join ', ').")
    $first = @($Unreadable | Where-Object ReadError | Select-Object -First 1)
    if ($first) { $lines.Add("First error ($($first[0].DisplayName)): $($first[0].ReadError)") }
    if ($context -and $context.PSObject.Properties['SysvolStatus'] -and $context.SysvolStatus) {
        $lines.Add("SYSVOL session: $($context.SysvolStatus)")
    }
    return ($lines -join "`n`n")
}
