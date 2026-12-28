function Get-AdsecCimSession {
    <#
    .SYNOPSIS
    Returns a CIM session to a server for the checks that read its registry, services or DNS zones: over
    WinRM first, then DCOM, as the Windows user running Maester. Tried once per server and connection (a
    failure is remembered, so every later check skips that server at once), and closed with the pack's LDAP
    context. DCOM is not tried when WinRM refused the account, since it would refuse it too. The first failure
    for a server is written as one warning. Returns Session (or $null), Protocol and Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName
    )

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return [pscustomobject]@{ Session = $null; Protocol = $null; Error = 'Not connected.' } }
    $sessions = if ($context.PSObject.Properties['CimSessions'] -and $null -ne $context.CimSessions) { $context.CimSessions } else { $null }
    $key = $ComputerName.ToLowerInvariant()
    if ($sessions -and $sessions.ContainsKey($key)) { return $sessions[$key] }

    $parameters = @{ ComputerName = $ComputerName; OperationTimeoutSec = 15; ErrorAction = 'Stop' }
    if ($context.PSObject.Properties['RemoteCredential'] -and $context.RemoteCredential) { $parameters['Credential'] = $context.RemoteCredential }
    $result = $null
    try {
        $session = New-CimSession @parameters
        $result = [pscustomobject]@{ Session = $session; Protocol = 'WinRM'; Error = $null }
    } catch {
        $winRmError = $_.Exception.Message
        $denied = $winRmError -match 'Access is denied' -or $_.Exception.HResult -eq -2147024891
        if ($denied) {
            $result = [pscustomobject]@{ Session = $null; Protocol = $null; Error = "WinRM: $winRmError" }
        } else {
            try {
                $session = New-CimSession @parameters -SessionOption (New-CimSessionOption -Protocol Dcom)
                $result = [pscustomobject]@{ Session = $session; Protocol = 'DCOM'; Error = $null }
            } catch {
                $result = [pscustomobject]@{ Session = $null; Protocol = $null; Error = "WinRM: $winRmError DCOM: $($_.Exception.Message)" }
            }
        }
        Write-Warning "ADSEC: could not open a CIM session to $ComputerName as $([Environment]::UserDomainName)\$([Environment]::UserName), so its server checks are skipped. Those checks need local administrator rights on the server. $($result.Error)"
    }
    if ($sessions) { $sessions[$key] = $result }
    return $result
}

function Get-AdsecRemoteRegistryValue {
    <#
    .SYNOPSIS
    Reads one value under HKEY_LOCAL_MACHINE on a server, through the CIM registry provider (StdRegProv).

    .DESCRIPTION
    Returns Status and Value (and Error):
      Read         the value was read
      NotSet       the key or the value does not exist
      Denied       the account may not read it
      Unreachable  no CIM session could be opened, or the provider failed
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        # Path below HKEY_LOCAL_MACHINE, for example 'SYSTEM\CurrentControlSet\Services\NTDS\Parameters'.
        [Parameter(Mandatory)]
        [string] $Key,

        [Parameter(Mandatory)]
        [string] $ValueName,

        [Parameter(Mandatory)]
        [ValidateSet('DWord', 'String', 'MultiString', 'Binary')]
        [string] $Type
    )

    $method = @{ DWord = 'GetDWORDValue'; String = 'GetStringValue'; MultiString = 'GetMultiStringValue'; Binary = 'GetBinaryValue' }[$Type]
    $output = @{ DWord = 'uValue'; String = 'sValue'; MultiString = 'sValue'; Binary = 'uValue' }[$Type]
    $call = Invoke-AdsecRegistryMethod -ComputerName $ComputerName -MethodName $method -Arguments @{ sSubKeyName = $Key; sValueName = $ValueName }
    if ($call.Status -ne 'Read' -and $null -ne $call.Result -and [int]$call.Result.ReturnValue -eq 1) {
        # 1: the value exists with another type than asked for (or, on some servers, does not exist). Look it up and read it as its own type.
        $types = @{ 1 = 'GetStringValue|sValue'; 2 = 'GetExpandedStringValue|sValue'; 3 = 'GetBinaryValue|uValue'; 4 = 'GetDWORDValue|uValue'; 7 = 'GetMultiStringValue|sValue'; 11 = 'GetQWORDValue|uValue' }
        $list = Invoke-AdsecRegistryMethod -ComputerName $ComputerName -MethodName 'EnumValues' -Arguments @{ sSubKeyName = $Key }
        $index = -1
        if ($list.Status -eq 'Read') {
            $names = @($list.Result.sNames)
            for ($i = 0; $i -lt $names.Count; $i++) { if ($names[$i] -eq $ValueName) { $index = $i; break } }
        }
        # Some servers return 1, not 2, for a value that does not exist under a key that does.
        if ($list.Status -eq 'Read' -and $index -lt 0) { return [pscustomobject]@{ Status = 'NotSet'; Value = $null; Error = $null } }
        if ($index -ge 0 -and $types.ContainsKey([int]@($list.Result.Types)[$index])) {
            $method, $output = $types[[int]@($list.Result.Types)[$index]] -split '\|'
            $call = Invoke-AdsecRegistryMethod -ComputerName $ComputerName -MethodName $method -Arguments @{ sSubKeyName = $Key; sValueName = $ValueName }
            if ($call.Status -eq 'Read') {
                $value = $call.Result.$output
                if ($output -eq 'uValue' -and $value -is [array]) { $value = [byte[]]$value }
                if ($method -eq 'GetMultiStringValue') { $value = @($value | Where-Object { $_ }) }
                return [pscustomobject]@{ Status = 'Read'; Value = $value; Error = $null }
            }
        }
    }
    if ($call.Status -ne 'Read') {
        $message = if ($call.Error) { "$($call.Error -replace '\.$', '') (value $ValueName)." } else { $null }
        return [pscustomobject]@{ Status = $call.Status; Value = $null; Error = $message }
    }
    $value = $call.Result.$output
    if ($Type -eq 'Binary' -and $null -ne $value) { $value = [byte[]]$value }
    if ($Type -eq 'MultiString') { $value = @($value | Where-Object { $_ }) }
    return [pscustomobject]@{ Status = 'Read'; Value = $value; Error = $null }
}

function Get-AdsecRemoteRegistrySubKey {
    <#
    .SYNOPSIS
    Lists the subkeys of a key under HKEY_LOCAL_MACHINE on a server. Returns Status (as for
    Get-AdsecRemoteRegistryValue), Names and Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $Key
    )

    $call = Invoke-AdsecRegistryMethod -ComputerName $ComputerName -MethodName 'EnumKey' -Arguments @{ sSubKeyName = $Key }
    $names = if ($call.Status -eq 'Read') { @($call.Result.sNames | Where-Object { $_ }) } else { @() }
    return [pscustomobject]@{ Status = $call.Status; Names = $names; Error = $call.Error }
}

function Invoke-AdsecRegistryMethod {
    <#
    .SYNOPSIS
    Calls a method of the CIM registry provider (StdRegProv) on a server for HKEY_LOCAL_MACHINE, and maps its
    return code to a status: Read (0), NotSet (2), Denied (5), else Unreachable.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        # Read-only StdRegProv methods only: the pack never writes to a server's registry.
        [Parameter(Mandatory)]
        [ValidateSet('GetDWORDValue', 'GetQWORDValue', 'GetStringValue', 'GetExpandedStringValue', 'GetMultiStringValue', 'GetBinaryValue', 'EnumKey', 'EnumValues', 'CheckAccess')]
        [string] $MethodName,

        [Parameter(Mandatory)]
        [hashtable] $Arguments
    )

    $cim = Get-AdsecCimSession -ComputerName $ComputerName
    if ($null -eq $cim.Session) { return [pscustomobject]@{ Status = 'Unreachable'; Result = $null; Error = $cim.Error } }
    $arguments = @{ hDefKey = [uint32]2147483650 } + $Arguments   # HKEY_LOCAL_MACHINE
    try {
        $result = Invoke-CimMethod -CimSession $cim.Session -Namespace 'root\cimv2' -ClassName 'StdRegProv' -MethodName $MethodName -Arguments $arguments -ErrorAction Stop
    } catch {
        return [pscustomobject]@{ Status = 'Unreachable'; Result = $null; Error = $_.Exception.Message }
    }
    $status = switch ([int]$result.ReturnValue) {
        0 { 'Read' }
        2 { 'NotSet' }
        5 { 'Denied' }
        default { 'Unreachable' }
    }
    $message = switch ($status) {
        'Denied' { "Access to HKLM\$($Arguments.sSubKeyName) is denied." }
        'Unreachable' { "The registry provider returned $($result.ReturnValue) for HKLM\$($Arguments.sSubKeyName)." }
        default { $null }
    }
    return [pscustomobject]@{ Status = $status; Result = $result; Error = $message }
}

function Get-AdsecRemoteService {
    <#
    .SYNOPSIS
    Reads a Windows service on a server through CIM (Win32_Service), once per connection.
    Returns Status (Read, NotInstalled or Unreachable), State (such as Running or Stopped), StartMode and Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $Name
    )

    $cache = Get-AdsecSessionCache
    $key = "Service|$($ComputerName.ToLowerInvariant())|$($Name.ToLowerInvariant())"
    if ($cache.ContainsKey($key)) { return $cache[$key] }

    $cim = Get-AdsecCimSession -ComputerName $ComputerName
    $result = if ($null -eq $cim.Session) {
        [pscustomobject]@{ Status = 'Unreachable'; State = $null; StartMode = $null; Error = $cim.Error }
    } else {
        try {
            $service = @(Get-CimInstance -CimSession $cim.Session -ClassName 'Win32_Service' -Filter "Name = '$($Name.Replace("'", "''"))'" -ErrorAction Stop)
            if ($service.Count -eq 0) {
                [pscustomobject]@{ Status = 'NotInstalled'; State = $null; StartMode = $null; Error = $null }
            } else {
                [pscustomobject]@{ Status = 'Read'; State = [string]$service[0].State; StartMode = [string]$service[0].StartMode; Error = $null }
            }
        } catch {
            [pscustomobject]@{ Status = 'Unreachable'; State = $null; StartMode = $null; Error = $_.Exception.Message }
        }
    }
    $cache[$key] = $result
    return $result
}

function Test-AdsecNamedPipe {
    <#
    .SYNOPSIS
    Tries to open a named pipe on a server over SMB, to tell whether the service behind it is listening.
    Returns Status: Open (it answered, even if access was refused), Absent (no such pipe within the time
    allowed), or Unreachable (the server could not be reached), with Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $Name,

        [int] $TimeoutMilliseconds = 5000
    )

    $pipe = [System.IO.Pipes.NamedPipeClientStream]::new($ComputerName, $Name, [System.IO.Pipes.PipeDirection]::InOut)
    try {
        $pipe.Connect($TimeoutMilliseconds)
        return [pscustomobject]@{ Status = 'Open'; Error = $null }
    } catch [System.TimeoutException] {
        return [pscustomobject]@{ Status = 'Absent'; Error = $null }
    } catch [System.UnauthorizedAccessException] {
        return [pscustomobject]@{ Status = 'Open'; Error = 'Access to the pipe was refused, but it exists.' }
    } catch {
        $inner = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        if ($inner -is [System.TimeoutException]) { return [pscustomobject]@{ Status = 'Absent'; Error = $null } }
        if ($inner -is [System.UnauthorizedAccessException]) { return [pscustomobject]@{ Status = 'Open'; Error = 'Access to the pipe was refused, but it exists.' } }
        return [pscustomobject]@{ Status = 'Unreachable'; Error = $inner.Message }
    } finally {
        $pipe.Dispose()
    }
}

function Get-AdsecDnsServerZone {
    <#
    .SYNOPSIS
    Reads the zones a server hosts as a DNS server (CIM class MicrosoftDNS_Zone), once per connection.
    Returns Status (Read, NotDnsServer or Unreachable), Zones (Name, ZoneType, DsIntegrated, AllowUpdate,
    SecureSecondaries, AutoCreated, Reverse) and Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName
    )

    $cache = Get-AdsecSessionCache
    $key = "DnsZones|$($ComputerName.ToLowerInvariant())"
    if ($cache.ContainsKey($key)) { return $cache[$key] }

    $cim = Get-AdsecCimSession -ComputerName $ComputerName
    $result = if ($null -eq $cim.Session) {
        [pscustomobject]@{ Status = 'Unreachable'; Zones = @(); Error = $cim.Error }
    } else {
        try {
            $zones = @(Get-CimInstance -CimSession $cim.Session -Namespace 'root\MicrosoftDNS' -ClassName 'MicrosoftDNS_Zone' -ErrorAction Stop | ForEach-Object {
                    [pscustomobject]@{
                        Name              = [string]$_.Name
                        ZoneType          = [int]$_.ZoneType
                        DsIntegrated      = [bool]$_.DsIntegrated
                        AllowUpdate       = if ($null -ne $_.AllowUpdate) { [int]$_.AllowUpdate } else { $null }
                        SecureSecondaries = if ($null -ne $_.SecureSecondaries) { [int]$_.SecureSecondaries } else { $null }
                        AutoCreated       = [bool]$_.AutoCreated
                        Reverse           = [bool]$_.Reverse
                    }
                })
            [pscustomobject]@{ Status = 'Read'; Zones = $zones; Error = $null }
        } catch {
            $message = $_.Exception.Message
            $status = if ($message -match 'namespace' -or [string]$_.Exception.NativeErrorCode -eq 'InvalidNamespace') { 'NotDnsServer' } else { 'Unreachable' }
            [pscustomobject]@{ Status = $status; Zones = @(); Error = $message }
        }
    }
    $cache[$key] = $result
    return $result
}

function Get-AdsecCaConfiguration {
    <#
    .SYNOPSIS
    Reads an enterprise CA's configuration from its server's registry (HKLM\SYSTEM\CurrentControlSet\
    Services\CertSvc\Configuration\<CA>), once per connection.

    .DESCRIPTION
    Returns Status (Read, NotFound when the server has no configuration for the CA, Denied or Unreachable),
    Error, and the values the AD CS server checks need: InterfaceFlags, AuditFilter, Security (the CA's permissions, as
    bytes), PolicyModule (the active policy module), EditFlags and DisableExtensionList (from it), and
    SystemRoot (the server's Windows folder). A value that is not set is $null.
    #>
    [CmdletBinding()]
    param(
        # An enterprise CA from Get-AdsecPkiState (Name, DnsHostName).
        [Parameter(Mandatory)]
        [pscustomobject] $Ca
    )

    $cache = Get-AdsecSessionCache
    $cacheKey = "CaConfiguration|$($Ca.DnsHostName)|$($Ca.Name)"
    if ($cache.ContainsKey($cacheKey)) { return $cache[$cacheKey] }

    $result = [pscustomobject]@{
        Status = 'Unreachable'; Error = $null; Host = $Ca.DnsHostName; Key = $null
        InterfaceFlags = $null; AuditFilter = $null; Security = $null; PolicyModule = $null; EditFlags = $null; DisableExtensionList = @(); SystemRoot = $null
    }
    if (-not $Ca.DnsHostName) {
        $result.Error = 'The CA object has no dNSHostName.'
    } else {
        $base = 'SYSTEM\CurrentControlSet\Services\CertSvc\Configuration'
        $list = Get-AdsecRemoteRegistrySubKey -ComputerName $Ca.DnsHostName -Key $base
        if ($list.Status -ne 'Read') {
            $result.Status = if ($list.Status -eq 'NotSet') { 'NotFound' } else { $list.Status }
            $result.Error = if ($list.Error) { $list.Error } else { "$base does not exist on $($Ca.DnsHostName)." }
        } else {
            $name = @($list.Names | Where-Object { $_ -eq $Ca.Name } | Select-Object -First 1)
            if ($name.Count -eq 0 -and $list.Names.Count -eq 1) { $name = @($list.Names[0]) }
            if ($name.Count -eq 0) {
                $result.Status = 'NotFound'
                $result.Error = "$($Ca.DnsHostName) has no configuration for the CA $($Ca.Name) (found: $(@($list.Names) -join ', '))."
            } else {
                $key = "$base\$($name[0])"
                $result.Key = $key
                $result.Status = 'Read'
                $values = [ordered]@{}
                foreach ($item in @(
                        @{ Name = 'InterfaceFlags'; Key = $key; Value = 'InterfaceFlags'; Type = 'DWord' }
                        @{ Name = 'AuditFilter'; Key = $key; Value = 'AuditFilter'; Type = 'DWord' }
                        @{ Name = 'Security'; Key = $key; Value = 'Security'; Type = 'Binary' }
                        @{ Name = 'PolicyModule'; Key = "$key\PolicyModules"; Value = 'Active'; Type = 'String' }
                        @{ Name = 'SystemRoot'; Key = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion'; Value = 'SystemRoot'; Type = 'String' }
                    )) {
                    $value = Get-AdsecRemoteRegistryValue -ComputerName $Ca.DnsHostName -Key $item.Key -ValueName $item.Value -Type $item.Type
                    if ($value.Status -in 'Denied', 'Unreachable') { $result.Status = $value.Status; $result.Error = $value.Error; break }
                    $values[$item.Name] = $value.Value
                }
                if ($result.Status -eq 'Read') {
                    $result.InterfaceFlags = $values['InterfaceFlags']
                    $result.AuditFilter = $values['AuditFilter']
                    $result.Security = $values['Security']
                    $result.PolicyModule = $values['PolicyModule']
                    $result.SystemRoot = $values['SystemRoot']
                    if ($result.PolicyModule) {
                        $policyKey = "$key\PolicyModules\$($result.PolicyModule)"
                        $edit = Get-AdsecRemoteRegistryValue -ComputerName $Ca.DnsHostName -Key $policyKey -ValueName 'EditFlags' -Type DWord
                        $disabled = Get-AdsecRemoteRegistryValue -ComputerName $Ca.DnsHostName -Key $policyKey -ValueName 'DisableExtensionList' -Type MultiString
                        foreach ($value in $edit, $disabled) {
                            if ($value.Status -in 'Denied', 'Unreachable') { $result.Status = $value.Status; $result.Error = $value.Error }
                        }
                        $result.EditFlags = $edit.Value
                        $result.DisableExtensionList = @($disabled.Value)
                    }
                }
            }
        }
    }
    $cache[$cacheKey] = $result
    return $result
}

function Get-AdsecWebEnrollmentState {
    <#
    .SYNOPSIS
    Works out whether a CA server runs the certificate web enrollment pages (/CertSrv) and how IIS protects
    them, from the server's files over its administrative share: the pages' folder, and IIS's
    applicationHost.config. Windows only; needs administrator rights on the server.

    .DESCRIPTION
    Returns Status (Read or Unreachable), Error, Installed, RequireSsl (the CertSrv application accepts
    HTTPS only), WindowsAuthentication (on for CertSrv) and ExtendedProtection (tokenChecking: None, Allow
    or Require). Settings not written for CertSrv in applicationHost.config take IIS's defaults: HTTP
    allowed and no extended protection.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        # The server's Windows folder (SystemRoot), such as C:\Windows.
        [Parameter(Mandatory)]
        [string] $SystemRoot
    )

    $result = [pscustomobject]@{ Status = 'Unreachable'; Error = $null; Installed = $false; RequireSsl = $false; WindowsAuthentication = $false; ExtendedProtection = 'None' }
    $share = Get-AdsecAdminSharePath -ComputerName $ComputerName -LocalPath $SystemRoot
    if (-not $share) { $result.Error = "Unexpected Windows folder '$SystemRoot'."; return $result }
    try {
        if (-not (Test-Path -LiteralPath $share -PathType Container)) { throw "$share could not be read (the administrative share needs administrator rights on the server)." }
        $pages = Join-Path $share 'System32\CertSrv'
        $result.Installed = (Test-Path -LiteralPath $pages -PathType Container) -and
            @(Get-ChildItem -LiteralPath $pages -Filter 'certfnsh.asp' -Recurse -Depth 1 -File -ErrorAction Stop).Count -gt 0
        if ($result.Installed) {
            $configPath = Join-Path $share 'System32\inetsrv\config\applicationHost.config'
            $config = [System.Xml.XmlDocument]::new()
            $config.XmlResolver = $null
            $config.Load($configPath)
            foreach ($location in $config.SelectNodes('/configuration/location')) {
                if ($location.GetAttribute('path') -notmatch '(^|/)CertSrv$') { continue }
                $access = $location.SelectSingleNode('system.webServer/security/access')
                if ($access -and ($access.GetAttribute('sslFlags') -split '\s*,\s*') -contains 'Ssl') { $result.RequireSsl = $true }
                $windows = $location.SelectSingleNode('system.webServer/security/authentication/windowsAuthentication')
                if ($windows) {
                    if ($windows.GetAttribute('enabled') -eq 'true') { $result.WindowsAuthentication = $true }
                    $protection = $windows.SelectSingleNode('extendedProtection')
                    if ($protection -and $protection.GetAttribute('tokenChecking')) { $result.ExtendedProtection = $protection.GetAttribute('tokenChecking') }
                }
            }
        }
        $result.Status = 'Read'
    } catch {
        $result.Error = $_.Exception.Message
    }
    return $result
}

function Get-AdsecAdminSharePath {
    <#
    .SYNOPSIS
    Turns a local path on a server (C:\Windows) into its path through the administrative share
    (\\server\C$\Windows), or $null when the path does not start with a drive letter.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $LocalPath
    )

    if ($LocalPath -notmatch '^([A-Za-z]):\\?(.*)$') { return $null }
    return "\\$ComputerName\$($Matches[1])`$\$($Matches[2])".TrimEnd('\')
}
function Get-AdsecRemoteCimInstance {
    <#
    .SYNOPSIS
    Reads the instances of a CIM class on a server (for example Win32_OperatingSystem). Returns Status
    (Read or Unreachable), Instances and Error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $ClassName,

        [string[]] $Property
    )

    $cim = Get-AdsecCimSession -ComputerName $ComputerName
    if ($null -eq $cim.Session) { return [pscustomobject]@{ Status = 'Unreachable'; Instances = @(); Error = $cim.Error } }
    try {
        $parameters = @{ CimSession = $cim.Session; ClassName = $ClassName; ErrorAction = 'Stop' }
        if ($Property) { $parameters['Property'] = $Property }
        return [pscustomobject]@{ Status = 'Read'; Instances = @(Get-CimInstance @parameters); Error = $null }
    } catch {
        return [pscustomobject]@{ Status = 'Unreachable'; Instances = @(); Error = "$ClassName could not be read: $($_.Exception.Message)" }
    }
}
