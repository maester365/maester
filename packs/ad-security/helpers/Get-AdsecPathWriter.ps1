function Get-AdsecPathWriter {
    <#
    .SYNOPSIS
    Works out, for a file on a share (a script or shortcut target that Group Policy points to), whether it
    can be read, and which principals outside Tier 0 can change it.

    .DESCRIPTION
    Returns Path, Status and Writers. Status is:
      Read          the file's (or, when it does not exist, its folder's) permissions were read
      HostNotFound  the server's name does not resolve, so anyone who can register that name in DNS (by
                    default, any authenticated user) can serve the file
      Unreachable   the server resolves but the file and its folder could not be read from here
    Writers lists, per principal outside Tier 0, Sid and Rights: rights on the file that change its
    content, permissions or owner; on its folder, rights to change the folder's permissions or owner, or
    to delete and create files (replace the file), or to create it when it does not exist; and ownership
    of either. SYSTEM, CREATOR OWNER, OWNER RIGHTS, Enterprise Domain Controllers and service SIDs are not
    listed. Inherit-only entries are ignored, and deny entries are not subtracted. Windows only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [pscustomobject] $Privileged
    )

    $result = [pscustomobject]@{ Path = $Path; Status = 'Unreachable'; Writers = @(); Error = $null }
    if ($Path -match '^\\\\([^\\]+)\\') {
        $hostName = $Matches[1]
        if (-not (Test-AdsecHostResolves -Name $hostName)) { $result.Status = 'HostNotFound'; return $result }
    }

    $folder = Split-Path -Path $Path -Parent
    $fileExists = Test-Path -LiteralPath $Path -PathType Leaf
    $fileAcl = $null; $folderAcl = $null
    try {
        if ($fileExists) { $fileAcl = Get-Acl -LiteralPath $Path -ErrorAction Stop }
        if ($folder -and (Test-Path -LiteralPath $folder -PathType Container)) { $folderAcl = Get-Acl -LiteralPath $folder -ErrorAction Stop }
    } catch {
        $result.Error = $_.Exception.Message
        return $result
    }
    if ($null -eq $fileAcl -and $null -eq $folderAcl) {
        $result.Error = 'Neither the file nor its folder could be found.'
        return $result
    }
    $result.Status = 'Read'

    $fileRights = if ($fileAcl) { ConvertFrom-AdsecFileAcl -Acl $fileAcl -Privileged $Privileged } else { @{} }
    $folderRights = if ($folderAcl) { ConvertFrom-AdsecFileAcl -Acl $folderAcl -Privileged $Privileged } else { @{} }
    $writers = [ordered]@{}
    foreach ($sid in @($fileRights.Keys) + @($folderRights.Keys) | Select-Object -Unique) {
        $onFile = if ($fileRights.ContainsKey($sid)) { $fileRights[$sid] } else { @() }
        $onFolder = if ($folderRights.ContainsKey($sid)) { $folderRights[$sid] } else { @() }
        $rights = [System.Collections.Generic.List[string]]::new()
        foreach ($right in $onFile) {
            if ($right -in 'Full control', 'Write', 'Append', 'Change permissions', 'Take ownership', 'Owner') { $rights.Add("$right (file)") }
        }
        foreach ($right in $onFolder) {
            if ($right -in 'Full control', 'Change permissions', 'Take ownership', 'Owner') { $rights.Add("$right (folder)") }
        }
        $canCreate = $onFolder -contains 'Create files'
        $canDelete = ($onFolder -contains 'Delete files') -or ($onFile -contains 'Delete')
        if ($canCreate -and (-not $fileExists -or $canDelete)) {
            $rights.Add($(if ($fileExists) { 'Replace the file (folder)' } else { 'Create the missing file (folder)' }))
        }
        if ($rights.Count -gt 0) { $writers[$sid] = [pscustomobject]@{ Sid = $sid; Rights = @($rights | Select-Object -Unique) } }
    }
    $result.Writers = @($writers.Values)
    if (-not $fileExists) { $result.Error = 'The file does not exist.' }
    return $result
}

function ConvertFrom-AdsecFileAcl {
    <#
    .SYNOPSIS
    Returns, from a file or folder's security descriptor (Get-Acl), a hashtable from the SID of each
    principal outside Tier 0 to the rights it holds that matter for changing what is there: Full control,
    Write, Append, Delete, Delete files, Create files, Change permissions, Take ownership, and Owner.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [object] $Acl,

        [Parameter(Mandatory)]
        [pscustomobject] $Privileged
    )

    $skip = 'S-1-5-18', 'S-1-5-19', 'S-1-5-20', 'S-1-3-0', 'S-1-3-4', 'S-1-5-9'
    $found = @{}
    $add = [System.Collections.Generic.List[object]]::new()
    foreach ($rule in $Acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
        if ([string]$rule.AccessControlType -ne 'Allow') { continue }
        if (([int]$rule.PropagationFlags -band [int][System.Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
        $add.Add([pscustomobject]@{ Sid = $rule.IdentityReference.Value; Mask = [long][int]$rule.FileSystemRights })
    }
    $owner = try { $Acl.GetOwner([System.Security.Principal.SecurityIdentifier]) } catch { $null }
    foreach ($entry in $add) {
        $sid = $entry.Sid
        if ($sid -in $skip -or $sid -like 'S-1-5-80-*' -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $Privileged -AsTrustee)) { continue }
        $mask = $entry.Mask -band 0xFFFFFFFFL
        $rights = [System.Collections.Generic.List[string]]::new()
        if (($mask -band 0x10000000) -or (($mask -band 0x1F01FF) -eq 0x1F01FF)) { $rights.Add('Full control') }
        else {
            if ($mask -band 0x40000000) { $mask = $mask -bor 0x116 }   # GENERIC_WRITE: write and append data, attributes
            if ($mask -band 0x2) { $rights.Add('Write'); $rights.Add('Create files') }
            if ($mask -band 0x4) { $rights.Add('Append') }
            if ($mask -band 0x10000) { $rights.Add('Delete') }
            if ($mask -band 0x40) { $rights.Add('Delete files') }
            if ($mask -band 0x40000) { $rights.Add('Change permissions') }
            if ($mask -band 0x80000) { $rights.Add('Take ownership') }
        }
        if ($rights.Count -eq 0) { continue }
        if (-not $found.ContainsKey($sid)) { $found[$sid] = [System.Collections.Generic.List[string]]::new() }
        foreach ($right in $rights) { if (-not $found[$sid].Contains($right)) { $found[$sid].Add($right) } }
    }
    if ($owner) {
        $sid = $owner.Value
        if ($sid -notin $skip -and $sid -notlike 'S-1-5-80-*' -and -not (Test-AdsecPrivilegedSid -Sid $sid -Privileged $Privileged -AsTrustee)) {
            if (-not $found.ContainsKey($sid)) { $found[$sid] = [System.Collections.Generic.List[string]]::new() }
            $found[$sid].Add('Owner')
        }
    }
    # Full control includes everything else.
    foreach ($sid in @($found.Keys)) {
        if ($found[$sid].Contains('Full control')) { $found[$sid] = [System.Collections.Generic.List[string]]@('Full control', 'Create files', 'Delete files', 'Delete') }
    }
    return $found
}

function Test-AdsecHostResolves {
    <#
    .SYNOPSIS
    Returns $true when a server name resolves to an address (DNS, or NetBIOS where Windows falls back to it).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Name
    )

    try {
        return (@([System.Net.Dns]::GetHostAddresses($Name)).Count -gt 0)
    } catch {
        return $false
    }
}

function Get-AdsecGpoPathCandidate {
    <#
    .SYNOPSIS
    Returns the file paths a Group Policy command line points to that can be checked from here: the
    command itself when it is a UNC path or a file in the GPO's own script folder, and any UNC paths in
    its parameters. Local paths (C:\..., %windir%\...) are on the computers the GPO applies to and are left
    out.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Command,

        [AllowEmptyString()]
        [AllowNull()]
        [string] $Parameters,

        # The folder a bare file name is relative to (the GPO's Scripts\Startup folder and so on).
        [string] $ScriptFolder
    )

    $paths = [System.Collections.Generic.List[string]]::new()
    $command = if ($Command) { $Command.Trim().Trim('"') } else { '' }
    if ($command -match '^\\\\[^\\]+\\') { $paths.Add($command) }
    elseif ($command -and $ScriptFolder -and $command -notmatch '^[A-Za-z]:' -and $command -notmatch '%' -and $command -notmatch '^\\') {
        # A bare name runs from the GPO's script folder when the file is there; otherwise it is a program
        # found on the computer's path (powershell.exe and so on), which is not checked.
        $local = Join-Path $ScriptFolder $command
        if (Test-Path -LiteralPath $local -PathType Leaf) { $paths.Add($local) }
    }
    foreach ($text in $Command, $Parameters) {
        if (-not $text) { continue }
        foreach ($match in [regex]::Matches($text, '\\\\[^\\\s"'',;|<>]+\\[^\s"'',;|<>]+')) {
            if (-not $paths.Contains($match.Value)) { $paths.Add($match.Value) }
        }
    }
    return $paths.ToArray()
}

function Get-AdsecForestDnsName {
    <#
    .SYNOPSIS
    Returns the DNS names of the domains in the connected forest (dnsRoot of the domain crossRef objects
    under CN=Partitions), or nothing when they cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return }
    $entries = try {
        @(Invoke-AdsecLdapSearch -BaseDN "CN=Partitions,$($context.ConfigurationNamingContext)" -Scope OneLevel `
                -Filter '(&(objectClass=crossRef)(systemFlags:1.2.840.113556.1.4.803:=2))' -Attributes 'dnsRoot')
    } catch { @() }
    @($entries | ForEach-Object { @($_.dnsRoot) } | Where-Object { $_ -is [string] -and $_ } | ForEach-Object { $_.TrimEnd('.').ToLowerInvariant() } | Select-Object -Unique)
}

function Get-AdsecForeignHost {
    <#
    .SYNOPSIS
    For a UNC path whose server is named by its full DNS name, returns that server's DNS domain when it is
    outside the given forest domains (so administrators of another domain or forest control the file), else
    $null. Short names and IP addresses cannot be placed, and return $null too.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [AllowEmptyCollection()]
        [string[]] $ForestDomain = @()
    )

    if (@($ForestDomain).Count -eq 0) { return $null }
    if ($Path -notmatch '^\\\\([^\\]+)\\') { return $null }
    $hostName = $Matches[1].TrimEnd('.').ToLowerInvariant()
    if ($hostName -notmatch '\.' -or $hostName -match '^[\d.]+$' -or $hostName -match ':') { return $null }
    foreach ($domain in $ForestDomain) {
        if ($hostName -eq $domain -or $hostName.EndsWith(".$domain")) { return $null }
    }
    return ($hostName -replace '^[^.]+\.', '')
}
