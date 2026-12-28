function Connect-AdsecLdap {
    <#
    .SYNOPSIS
    Opens the pack's LDAP connection to Active Directory. Connect-Maester -Service ADSEC.Ldap calls it.

    .DESCRIPTION
    Maester keeps its own Active Directory connection and credential private, so the pack connects again.
    By default it connects to the domain controller that Connect-Maester -Service ActiveDirectory resolved,
    with the same TLS mode, so run both in one call:

        Connect-Maester -Service ActiveDirectory, ADSEC.Ldap

    Pass the same credential to both when Maester connects with one; otherwise the pack signs in as the
    current Windows user:

        Connect-Maester -Service ActiveDirectory, ADSEC.Ldap -ActiveDirectoryCredential $cred `
            -ServiceSetting @{ 'ADSEC.Ldap' = @{ Credential = $cred } }

    Needs Windows. With a credential, an authenticated SMB session to the server's SYSVOL share is opened
    too, for the checks that read Group Policy files.

    Settings can also come from Connections."ADSEC.Ldap" in maester-config.json (not the credential) or
    from MAESTER_ADSEC_LDAP_SERVER.
    #>
    [CmdletBinding()]
    param(
        # The account to sign in with. The current Windows user when not given.
        [pscredential] $Credential,

        # The domain controller to connect to. The one Maester's Active Directory connection uses when not given.
        [string] $Server
    )

    # The checks read SIDs and access control lists with .NET types that exist on Windows only.
    if (-not $IsWindows) {
        throw 'The Active Directory Security pack needs Windows: .NET reads SIDs and access control lists only there. Run Maester on a Windows computer to use ADSEC.Ldap.'
    }

    $state = Get-MtADDomainState -Categories @('Domain')
    $evidence = if ($state) { $state.ProtocolEvidence } else { $null }
    $rootDse = if ($state) { $state.RootDSE } else { $null }
    if (-not $Server) {
        if ($evidence -and $evidence.ResolvedServer) { $Server = [string]$evidence.ResolvedServer }
        elseif ($rootDse -and $rootDse.DnsHostName) { $Server = [string]$rootDse.DnsHostName }
        else { throw 'Connect to Active Directory first (Connect-Maester -Service ActiveDirectory, ADSEC.Ldap), or give the Server setting.' }
    }

    $tlsMode = if ($evidence -and $evidence.TlsMode) { [string]$evidence.TlsMode } else { 'Ldaps' }
    $skipCertificateCheck = [bool]($evidence -and $evidence.SkipCertificateCheck)
    $port = if ($tlsMode -eq 'Ldaps') { 636 } else { 389 }

    $identifier = [System.DirectoryServices.Protocols.LdapDirectoryIdentifier]::new($Server, $port, $true, $false)
    $connection = if ($Credential) {
        [System.DirectoryServices.Protocols.LdapConnection]::new($identifier, $Credential.GetNetworkCredential())
    } else {
        [System.DirectoryServices.Protocols.LdapConnection]::new($identifier)
    }
    $connection.AuthType = [System.DirectoryServices.Protocols.AuthType]::Negotiate
    $connection.Timeout = [timespan]::FromSeconds(120)
    $options = $connection.SessionOptions
    $options.ProtocolVersion = 3
    $options.ReferralChasing = [System.DirectoryServices.Protocols.ReferralChasingOptions]::None
    if ($skipCertificateCheck) {
        $options.VerifyServerCertificate = { param($conn, $cert) $true }
    }
    switch ($tlsMode) {
        'Ldaps' { $options.SecureSocketLayer = $true }
        'StartTls' { $options.StartTransportLayerSecurity($null) }
        default {
            # Without TLS, Negotiate still signs and seals the session.
            $options.Signing = $true
            $options.Sealing = $true
        }
    }
    $connection.Bind()

    # The naming contexts come from the server itself, so a Server setting different from Maester's target works.
    $rootRequest = [System.DirectoryServices.Protocols.SearchRequest]::new('', '(objectClass=*)', [System.DirectoryServices.Protocols.SearchScope]::Base,
        [string[]]@('defaultNamingContext', 'rootDomainNamingContext', 'configurationNamingContext', 'schemaNamingContext', 'dnsHostName'))
    $rootEntry = ([System.DirectoryServices.Protocols.SearchResponse]$connection.SendRequest($rootRequest)).Entries[0]

    $context = [pscustomobject]@{
        Connection                 = $connection
        Server                     = $Server
        TlsMode                    = $tlsMode
        Account                    = if ($Credential) { $Credential.UserName } else { [System.Security.Principal.WindowsIdentity]::GetCurrent().Name }
        Domain                     = ''
        Forest                     = ''
        DefaultNamingContext       = Get-AdsecEntryValue -Entry $rootEntry -Name 'defaultNamingContext'
        RootDomainNamingContext    = Get-AdsecEntryValue -Entry $rootEntry -Name 'rootDomainNamingContext'
        ConfigurationNamingContext = Get-AdsecEntryValue -Entry $rootEntry -Name 'configurationNamingContext'
        SchemaNamingContext        = Get-AdsecEntryValue -Entry $rootEntry -Name 'schemaNamingContext'
        DomainSid                  = $null
        RootDomainSid              = $null
        SysvolDrive                = $null
        SysvolStatus               = ''
        # For the checks that read servers' registry and services over CIM (WinRM, then DCOM): the same
        # credential as LDAP, kept only in memory for this connection, and the sessions opened with it.
        RemoteCredential           = $null
        CimSessions                = @{}
        ConnectedAt                = Get-Date
    }
    $context.Domain = ConvertTo-AdsecDnsName -DistinguishedName $context.DefaultNamingContext
    if ($Credential) {
        $context.RemoteCredential = if ($Credential.UserName -notmatch '[\\@]' -and $context.Domain) { [pscredential]::new("$($context.Domain)\$($Credential.UserName)", $Credential.Password) } else { $Credential }
    }
    $context.Forest = ConvertTo-AdsecDnsName -DistinguishedName $context.RootDomainNamingContext

    # Keep the state now: the searches below read the connection from it.
    Set-MtConnectionState -Value $context -Account $context.Account -Tenant $context.Domain

    $domainEntry = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Scope Base -Filter '(objectClass=domain)' -Attributes 'objectSid'
    if ($domainEntry -and $domainEntry.objectSid) {
        $context.DomainSid = [System.Security.Principal.SecurityIdentifier]::new([byte[]]$domainEntry.objectSid, 0)
    }

    # The forest root's SID, for Enterprise Admins (-519) and Enterprise Read-only Domain Controllers (-498).
    # In a single-domain forest it is the domain's own SID. In a child domain it is read from the trust to the
    # forest root, when the domain has one; otherwise it stays $null and the checks say so.
    if ($context.DefaultNamingContext -eq $context.RootDomainNamingContext) {
        $context.RootDomainSid = $context.DomainSid
    } else {
        $trust = Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel `
            -Filter "(&(objectClass=trustedDomain)(trustPartner=$($context.Forest)))" -Attributes 'securityIdentifier' | Select-Object -First 1
        if ($trust -and $trust.securityIdentifier) {
            $context.RootDomainSid = [System.Security.Principal.SecurityIdentifier]::new([byte[]]$trust.securityIdentifier, 0)
        }
    }

    # SYSVOL for the Group Policy file checks. Read it as the current Windows user when that works; only
    # when it does not, and a credential was given, open an SMB session as that account. A credentialed
    # session changes how every connection to the server signs in, so it is never opened unless needed,
    # and it is closed again if it does not help.
    $sysvolRoot = "\\$Server\SYSVOL"
    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    if (Test-AdsecFolder -Path $sysvolRoot) {
        $context.SysvolStatus = "$sysvolRoot is read as the current Windows user ($currentUser)."
    } elseif (-not $Credential) {
        $context.SysvolStatus = "$sysvolRoot could not be read as the current Windows user ($currentUser), and no credential was given."
    } else {
        Remove-PSDrive -Name 'ADSECSYSVOL' -Scope Global -Force -ErrorAction SilentlyContinue
        # SMB needs a domain-qualified name: a bare user name can be taken as a local account of the server.
        $smbCredential = $Credential
        if ($Credential.UserName -notmatch '[\\@]' -and $context.Domain) {
            $smbCredential = [pscredential]::new("$($context.Domain)\$($Credential.UserName)", $Credential.Password)
        }
        try {
            $drive = New-PSDrive -Name 'ADSECSYSVOL' -PSProvider FileSystem -Root $sysvolRoot -Credential $smbCredential -Scope Global -ErrorAction Stop
            if (Test-AdsecFolder -Path $sysvolRoot) {
                $context.SysvolDrive = $drive.Name
                $context.SysvolStatus = "$sysvolRoot could not be read as $currentUser, so a session was opened as $($smbCredential.UserName)."
            } else {
                Remove-PSDrive -Name $drive.Name -Scope Global -Force -ErrorAction SilentlyContinue
                $context.SysvolStatus = "$sysvolRoot could not be read as $currentUser, nor through a session as $($smbCredential.UserName)."
            }
        } catch {
            $context.SysvolStatus = "$sysvolRoot could not be read as $currentUser, and a session as $($smbCredential.UserName) failed: $($_.Exception.Message)"
        }
    }
    if (-not $context.SysvolStatus.Contains(' is read as') -and -not $context.SysvolDrive) {
        Write-Warning "ADSEC: $($context.SysvolStatus) The Group Policy file checks will report Investigate."
    }
    Set-MtConnectionState -Value $context -Account $context.Account -Tenant $context.Domain
}

function Test-AdsecLdap {
    <#
    .SYNOPSIS
    Returns $true when the pack's LDAP connection is open. Tests that need ADSEC.Ldap are skipped otherwise.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-MtConnectionState
    [bool]($context -and $context.Connection)
}

function Disconnect-AdsecLdap {
    <#
    .SYNOPSIS
    Closes the pack's LDAP connection and its SYSVOL session.
    #>
    [CmdletBinding()]
    param()

    $context = Get-MtConnectionState
    if ($context) {
        if ($context.SysvolDrive) { Remove-PSDrive -Name $context.SysvolDrive -Scope Global -Force -ErrorAction SilentlyContinue }
        if ($context.PSObject.Properties['CimSessions'] -and $context.CimSessions) {
            foreach ($entry in @($context.CimSessions.Values)) { if ($entry.Session) { Remove-CimSession -CimSession $entry.Session -ErrorAction SilentlyContinue } }
        }
        if ($context.Connection) { $context.Connection.Dispose() }
    }
    Clear-MtConnectionState
}

function Get-AdsecEntryValue {
    <#
    .SYNOPSIS
    Returns the first value of an attribute of a raw SearchResultEntry as a string, or '' when it has none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [System.DirectoryServices.Protocols.SearchResultEntry] $Entry,
        [Parameter(Mandatory)] [string] $Name
    )

    $attribute = $Entry.Attributes[$Name]
    if ($attribute -and $attribute.Count -gt 0) { return [string]$attribute[0] }
    return ''
}
function Test-AdsecFolder {
    <#
    .SYNOPSIS
    Returns $true when a folder (a UNC path included) can be opened.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    try {
        return [bool](Get-Item -LiteralPath $Path -Force -ErrorAction Stop).PSIsContainer
    } catch {
        return $false
    }
}
