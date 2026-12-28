# Shared setup for the Active Directory Security pack's unit tests. Dot-source it from BeforeAll:
#   BeforeAll { . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1 }
#
# Loads Maester from this repository (for the [MaesterTest] attribute type and the commands the helpers call),
# then the pack's helpers and checks, so tests can call and mock them directly.

$script:PackRoot = (Resolve-Path "$PSScriptRoot/../../../../packs/ad-security").Path
$moduleManifest = (Resolve-Path "$PSScriptRoot/../../../Maester.psd1").Path
$loaded = Get-Module Maester | Where-Object { $_.ModuleBase -eq (Split-Path $moduleManifest -Parent) }
if (-not $loaded) { Import-Module $moduleManifest -Force -WarningAction SilentlyContinue -ErrorAction Stop }

foreach ($file in Get-ChildItem -Path (Join-Path $script:PackRoot 'helpers'), (Join-Path $script:PackRoot 'tests') -Filter '*.ps1' -Recurse) {
    . $file.FullName
}

$script:DomainSid = 'S-1-5-21-1111111111-2222222222-3333333333'

function New-TestLdapContext {
    param([string] $DomainSid = $script:DomainSid, [string] $RootDomainSid = $script:DomainSid)
    [pscustomobject]@{
        Connection                 = 'stub'
        Server                     = 'dc01.lab.test'
        Account                    = 'LAB\tester'
        Domain                     = 'lab.test'
        Forest                     = 'lab.test'
        DefaultNamingContext       = 'DC=lab,DC=test'
        RootDomainNamingContext    = 'DC=lab,DC=test'
        ConfigurationNamingContext = 'CN=Configuration,DC=lab,DC=test'
        SchemaNamingContext        = 'CN=Schema,CN=Configuration,DC=lab,DC=test'
        DomainSid                  = if ($DomainSid) { [System.Security.Principal.SecurityIdentifier]$DomainSid } else { $null }
        RootDomainSid              = if ($RootDomainSid) { [System.Security.Principal.SecurityIdentifier]$RootDomainSid } else { $null }
        SysvolDrive                = $null
        ConnectedAt                = [datetime]'2026-01-01'
    }
}

function ConvertFrom-TestMarkdown {
    <#
    .SYNOPSIS
    Returns result markdown as the report shows it: without the backslashes Get-MtSafeMarkdown adds to values.
    Escaped pipes stay escaped, so a pipe in a value is never taken for a column border.
    #>
    param([string] $Text)
    return $Text -replace '\\([\\`*_\[\]()!<>~:@.&])', '$1'
}

function New-TestAcl {
    return , [System.Security.AccessControl.RawAcl]::new(4, 8)
}

function Add-TestObjectAce {
    <# Adds an allow (or deny) object ACE to a RawAcl. #>
    param(
        [Parameter(Mandatory)] [System.Security.AccessControl.RawAcl] $Acl,
        [Parameter(Mandatory)] [string] $Sid,
        [int] $Mask = 0x100,
        [guid] $ObjectType = [guid]::Empty,
        [guid] $InheritedObjectType = [guid]::Empty,
        [switch] $InheritOnly,
        [switch] $Deny,
        [switch] $Inherited
    )
    $flags = if ($InheritOnly) { [System.Security.AccessControl.AceFlags]'ContainerInherit, InheritOnly' } else { [System.Security.AccessControl.AceFlags]::None }
    if ($Inherited) { $flags = $flags -bor [System.Security.AccessControl.AceFlags]::Inherited }
    $objectFlags = [System.Security.AccessControl.ObjectAceFlags]::None
    if ($ObjectType -ne [guid]::Empty) { $objectFlags = $objectFlags -bor [System.Security.AccessControl.ObjectAceFlags]::ObjectAceTypePresent }
    if ($InheritedObjectType -ne [guid]::Empty) { $objectFlags = $objectFlags -bor [System.Security.AccessControl.ObjectAceFlags]::InheritedObjectAceTypePresent }
    $qualifier = if ($Deny) { [System.Security.AccessControl.AceQualifier]::AccessDenied } else { [System.Security.AccessControl.AceQualifier]::AccessAllowed }
    $ace = if ($objectFlags -eq [System.Security.AccessControl.ObjectAceFlags]::None) {
        [System.Security.AccessControl.CommonAce]::new($flags, $qualifier, $Mask, [System.Security.Principal.SecurityIdentifier]$Sid, $false, $null)
    } else {
        [System.Security.AccessControl.ObjectAce]::new($flags, $qualifier, $Mask, [System.Security.Principal.SecurityIdentifier]$Sid, $objectFlags, $ObjectType, $InheritedObjectType, $false, $null)
    }
    $Acl.InsertAce($Acl.Count, $ace)
}

function ConvertTo-TestSecurityDescriptorBytes {
    <# Builds self-relative nTSecurityDescriptor bytes from an owner and a RawAcl. #>
    param(
        [Parameter(Mandatory)] [System.Security.AccessControl.RawAcl] $Acl,
        [string] $Owner = "$script:DomainSid-512",
        [switch] $Protected
    )
    $flags = [System.Security.AccessControl.ControlFlags]'DiscretionaryAclPresent, SelfRelative'
    if ($Protected) { $flags = $flags -bor [System.Security.AccessControl.ControlFlags]::DiscretionaryAclProtected }
    $sd = [System.Security.AccessControl.RawSecurityDescriptor]::new(
        $flags,
        [System.Security.Principal.SecurityIdentifier]$Owner, $null, $null, $Acl)
    $bytes = [byte[]]::new($sd.BinaryLength)
    $sd.GetBinaryForm($bytes, 0)
    return , $bytes
}

function ConvertTo-TestSidBytes {
    param([Parameter(Mandatory)] [string] $Sid)
    $s = [System.Security.Principal.SecurityIdentifier]$Sid
    $bytes = [byte[]]::new($s.BinaryLength)
    $s.GetBinaryForm($bytes, 0)
    return , $bytes
}

# A GPO folder in TestDrive with the given files: relative path -> text (written as UTF-16, like the
# security template) or bytes.
function New-TestGpo {
    param([string] $Name, [hashtable] $Files = @{}, [switch] $Unreadable)
    $guid = "{$([guid]::NewGuid().ToString().ToUpperInvariant())}"
    $folder = Join-Path $TestDrive "sysvol\lab.test\Policies\$guid"
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    foreach ($relative in $Files.Keys) {
        $path = Join-Path $folder $relative
        New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
        if ($Files[$relative] -is [byte[]]) { [System.IO.File]::WriteAllBytes($path, $Files[$relative]) }
        elseif ($relative -like '*.xml') { Set-Content -LiteralPath $path -Value $Files[$relative] -Encoding utf8 }
        else { Set-Content -LiteralPath $path -Value $Files[$relative] -Encoding Unicode }
    }
    [pscustomobject]@{
        DisplayName = $Name; DistinguishedName = "CN=$guid,CN=Policies,CN=System,DC=lab,DC=test"; Guid = $guid; FileSysPath = $folder
        Readable = -not $Unreadable; ReadError = if ($Unreadable) { "\\dc01\SysVol\$guid`: Access is denied." } else { $null }
    }
}

function New-TestRegistryPol {
    param([object[]] $Entries)
    $stream = [System.IO.MemoryStream]::new()
    $writer = [System.IO.BinaryWriter]::new($stream)
    $u = [System.Text.Encoding]::Unicode
    $writer.Write([System.Text.Encoding]::ASCII.GetBytes('PReg')); $writer.Write([uint32]1)
    foreach ($entry in $Entries) {
        $data = if ($entry.Type -eq 4) { [System.BitConverter]::GetBytes([uint32]$entry.Value) } else { $u.GetBytes("$($entry.Value)`0") }
        $writer.Write($u.GetBytes('[')); $writer.Write($u.GetBytes("$($entry.Key)`0")); $writer.Write($u.GetBytes(';'))
        $writer.Write($u.GetBytes("$($entry.Name)`0")); $writer.Write($u.GetBytes(';'))
        $writer.Write([uint32]$entry.Type); $writer.Write($u.GetBytes(';'))
        $writer.Write([uint32]$data.Length); $writer.Write($u.GetBytes(';'))
        $writer.Write([byte[]]$data); $writer.Write($u.GetBytes(']'))
    }
    $writer.Flush()
    return , $stream.ToArray()
}

function New-TestFileSecurity {
    param([string] $Owner = 'S-1-5-32-544', [hashtable] $Allow = @{}, [switch] $Directory)
    $security = if ($Directory) { [System.Security.AccessControl.DirectorySecurity]::new() } else { [System.Security.AccessControl.FileSecurity]::new() }
    $security.SetOwner([System.Security.Principal.SecurityIdentifier]$Owner)
    foreach ($sid in $Allow.Keys) {
        $security.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new(
                [System.Security.Principal.SecurityIdentifier]$sid, [System.Security.AccessControl.FileSystemRights]$Allow[$sid], 'Allow'))
    }
    return $security
}
