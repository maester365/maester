function Get-AdsecLdapContext {
    <#
    .SYNOPSIS
    Returns the pack's LDAP context: an open connection to the domain controller Maester's Active Directory
    connection validated, the server, the account, the naming contexts and the domain and forest root SIDs.

    .DESCRIPTION
    The pack has no connection of its own. The first call after Connect-Maester -Service ActiveDirectory opens one
    with New-MtADLdapConnection, which uses the same domain controller, authentication mode, TLS mode and
    credential as Maester, and keeps it until Active Directory is connected again. Returns $null when Active
    Directory is not connected; tests declare Service = 'ActiveDirectory', so the engine skips them before that can
    happen.

    SYSVOL and the servers (domain controllers, CAs, DNS servers) are read as the current Windows user: the
    credential given to Connect-Maester binds LDAP only.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    # The pack reads security descriptors and SIDs with Windows-only .NET types, SYSVOL over SMB and servers over CIM.
    if (-not $IsWindows) { return $null }

    $current = try { New-MtADLdapConnection -MetadataOnly -ErrorAction Stop } catch { $null }
    if ($null -eq $current) {
        Close-AdsecLdapContext
        return $null
    }
    if ($script:AdsecContext -and $script:AdsecContext.ConnectionId -eq $current.ConnectionId) {
        # Still the same Active Directory connection: keep the context already built.
        return $script:AdsecContext
    }
    Close-AdsecLdapContext
    $shared = try { New-MtADLdapConnection -ErrorAction Stop } catch { $null }
    if ($null -eq $shared) { return $null }

    $connection = $shared.Connection
    $rootRequest = [System.DirectoryServices.Protocols.SearchRequest]::new('', '(objectClass=*)', [System.DirectoryServices.Protocols.SearchScope]::Base,
        [string[]]@('defaultNamingContext', 'rootDomainNamingContext', 'configurationNamingContext', 'schemaNamingContext'))
    $rootEntry = ([System.DirectoryServices.Protocols.SearchResponse]$connection.SendRequest($rootRequest)).Entries[0]
    $rootValue = { param($name) $attribute = $rootEntry.Attributes[$name]; if ($attribute -and $attribute.Count -gt 0) { [string]$attribute[0] } else { '' } }

    $context = [pscustomobject]@{
        Connection                 = $connection
        ConnectionId               = $shared.ConnectionId
        Server                     = $shared.Server
        TlsMode                    = $shared.TlsMode
        Account                    = $shared.Account
        Domain                     = ''
        Forest                     = ''
        DefaultNamingContext       = & $rootValue 'defaultNamingContext'
        RootDomainNamingContext    = & $rootValue 'rootDomainNamingContext'
        ConfigurationNamingContext = & $rootValue 'configurationNamingContext'
        SchemaNamingContext        = & $rootValue 'schemaNamingContext'
        DomainSid                  = $null
        RootDomainSid              = $null
        SysvolDrive                = $null
        SysvolStatus               = ''
        # CIM sessions to servers, opened as the current Windows user and closed with the context.
        RemoteCredential           = $null
        CimSessions                = @{}
        ConnectedAt                = Get-Date
    }
    $context.Domain = ConvertTo-AdsecDnsName -DistinguishedName $context.DefaultNamingContext
    $context.Forest = ConvertTo-AdsecDnsName -DistinguishedName $context.RootDomainNamingContext
    # Keep the context now: the searches below read the connection from it.
    $script:AdsecContext = $context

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
        $partner = ConvertTo-AdsecLdapFilterValue -Value $context.Forest
        $trust = Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel `
            -Filter "(&(objectClass=trustedDomain)(trustPartner=$partner))" -Attributes 'securityIdentifier' | Select-Object -First 1
        if ($trust -and $trust.securityIdentifier) {
            $context.RootDomainSid = [System.Security.Principal.SecurityIdentifier]::new([byte[]]$trust.securityIdentifier, 0)
        }
    }

    $sysvolRoot = "\\$($context.Server)\SYSVOL"
    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $readable = try { [bool](Get-Item -LiteralPath $sysvolRoot -Force -ErrorAction Stop).PSIsContainer } catch { $false }
    if ($readable) {
        $context.SysvolStatus = "$sysvolRoot is read as the current Windows user ($currentUser)."
    } else {
        $context.SysvolStatus = "$sysvolRoot could not be read as the current Windows user ($currentUser). SYSVOL and the servers are read as the Windows user running Maester, not with the credential given to Connect-Maester; run PowerShell as an account that can read SYSVOL (for example with runas /netonly)."
        Write-Warning "ADSEC: $($context.SysvolStatus) The Group Policy file checks will report Investigate."
    }
    return $context
}

function Close-AdsecLdapContext {
    <#
    .SYNOPSIS
    Closes the pack's LDAP connection and the CIM sessions it opened, when Active Directory is disconnected or
    connected again.
    #>
    [CmdletBinding()]
    param()

    $context = $script:AdsecContext
    $script:AdsecContext = $null
    if ($null -eq $context) { return }
    foreach ($entry in @($context.CimSessions.Values)) {
        if ($entry.Session) { Remove-CimSession -CimSession $entry.Session -ErrorAction SilentlyContinue }
    }
    if ($context.Connection -is [System.IDisposable]) { $context.Connection.Dispose() }
}

function Get-AdsecSessionCache {
    <#
    .SYNOPSIS
    Returns the pack's cache for the current run: a hashtable that helpers keep expensive lookups in (the
    schema map, the privileged principals, what was read from CA servers and DNS servers). It is emptied
    when the connection changes and when a new Invoke-Maester or Invoke-MtTest run starts, so a run after
    a fix sees the fix.

    .DESCRIPTION
    Maester resolves its configuration afresh at the start of every run (Invoke-Maester and a standalone
    Invoke-MtTest alike), so the configuration object in the session identifies the run. Outside a run
    there is none, and the cache lasts as long as the connection.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $context = Get-AdsecLdapContext
    # A new context (a new Active Directory connection) gets a new ConnectedAt.
    $key = if ($context) { '{0}|{1:o}' -f $context.ConnectionId, $context.ConnectedAt } else { '' }
    $run = try { (Get-MtSession -Verbose:$false)['MaesterConfig'] } catch { $null }
    if (-not $script:AdsecCache -or $script:AdsecCache.Key -ne $key -or
        ($null -ne $run -and -not [object]::ReferenceEquals($script:AdsecCache.Run, $run))) {
        $script:AdsecCache = @{ Key = $key; Run = $run; Items = @{} }
    }
    return $script:AdsecCache.Items
}
