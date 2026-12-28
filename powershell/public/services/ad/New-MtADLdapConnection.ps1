function New-MtADLdapConnection {
    <#
    .SYNOPSIS
    Opens an LDAP connection to the domain controller that Connect-Maester -Service ActiveDirectory validated.

    .DESCRIPTION
    Returns a new, bound System.DirectoryServices.Protocols.LdapConnection to the same domain controller, with the
    same authentication mode (Negotiate, Kerberos, Ntlm or Basic), TLS mode and credential as Maester's Active
    Directory connection, so a custom test or a Maester Pack can run its own LDAP searches without connecting again
    or asking for the credential a second time. The credential is used to bind the connection and is never returned.

    The result has Connection (the LdapConnection), Server, Domain, Forest, DefaultNamingContext,
    ConfigurationNamingContext, SchemaNamingContext, TlsMode, AuthenticationMode, Account (the user name of the
    credential, or the current user when Maester connected without one) and ConnectionId, which changes whenever
    Connect-Maester connects to Active Directory again.

    The caller owns the connection: dispose it when finished. Throws when Active Directory is not connected.

    The connection is not limited to searches: any request sent on it runs as the connected account, and Active
    Directory's permissions are the only limit. Maester itself only reads, so connect Maester with a read-only
    account, and run only packs and custom tests you trust.

    With -MetadataOnly, returns the same object with Connection set to $null and opens nothing, so a caller that
    keeps a connection open can compare ConnectionId cheaply and open a new connection only when it has changed.

    Searches made on the connection do not go through Maester's Active Directory cache. Prefer Invoke-MtADQuery,
    which caches its results for the session, unless you need a control it does not offer (such as deleted objects)
    or many searches of your own. A run still reports on one snapshot: read each object once per run.

    .EXAMPLE
    $ad = New-MtADLdapConnection
    try {
        $request = [System.DirectoryServices.Protocols.SearchRequest]::new($ad.DefaultNamingContext, '(objectClass=domain)', 'Base', 'objectSid')
        $ad.Connection.SendRequest($request)
    } finally {
        $ad.Connection.Dispose()
    }

    Reads the domain object over Maester's Active Directory connection.

    .PARAMETER MetadataOnly
    Returns the server, naming contexts, account and ConnectionId without opening a connection.

    .EXAMPLE
    if (-not (Get-Variable -Name ad -Scope Script -ErrorAction Ignore)) { $script:ad = $null }
    $current = New-MtADLdapConnection -MetadataOnly
    if ($null -eq $script:ad -or $script:ad.ConnectionId -ne $current.ConnectionId) {
        if ($null -ne $script:ad) { $script:ad.Connection.Dispose() }
        $script:ad = New-MtADLdapConnection
    }

    Keeps one connection for the run and opens a new one only after Connect-Maester connects to Active Directory again.

    .LINK
    https://maester.dev/docs/commands/New-MtADLdapConnection
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory LDAP client object; it changes nothing in Active Directory.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch] $MetadataOnly
    )

    $evidence = $__MtSession.ADConnection
    if (-not (Test-MtConnection -Service ActiveDirectory) -or $null -eq $evidence -or -not $evidence.ProtocolValidated -or
        [string]::IsNullOrWhiteSpace($evidence.ResolvedServer)) {
        throw 'Active Directory is not connected. Run Connect-Maester -Service ActiveDirectory first.'
    }

    # The host the connection binds to, by the same rule as New-MtAdProtocolConnection: without TLS, a plaintext
    # password goes only to the server the user named.
    $server = if ($evidence.TlsMode -eq 'None' -and [bool]$evidence.AllowPlaintextPassword -and
        -not [string]::IsNullOrWhiteSpace($evidence.RequestedServer)) {
        [string]$evidence.RequestedServer
    } else {
        [string]$evidence.ResolvedServer
    }
    Write-Verbose "Using the Active Directory connection to $server ($($evidence.AuthenticationMode), $($evidence.TlsMode))."
    # Built from the validated evidence: the domain controller is never discovered again here.
    $connection = if ($MetadataOnly) { $null } else { New-MtAdProtocolConnection -ProtocolEvidence $evidence }

    $account = if ($null -ne $__MtSession.ADCredential) {
        $__MtSession.ADCredential.UserName
    } elseif ($IsWindows) {
        [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    } else {
        [Environment]::UserName
    }

    # The connection state stays in the session until Connect-Maester connects again, which stores a new one. Tag
    # each state with an identifier the first time it is used here, so a new connection always gets a new one.
    $generation = if ($evidence -is [System.Collections.IDictionary]) {
        if (-not $evidence.Contains('LdapConnectionGeneration')) { $evidence['LdapConnectionGeneration'] = [guid]::NewGuid().ToString() }
        $evidence['LdapConnectionGeneration']
    } else {
        if (-not $evidence.PSObject.Properties['LdapConnectionGeneration']) {
            $evidence | Add-Member -NotePropertyName LdapConnectionGeneration -NotePropertyValue ([guid]::NewGuid().ToString())
        }
        $evidence.LdapConnectionGeneration
    }
    $identity = '{0}|{1}|{2}|{3}|{4}' -f $server, $evidence.AuthenticationMode, $evidence.TlsMode, $account, $generation

    [pscustomobject]@{
        Connection                 = $connection
        Server                     = $server
        Domain                     = [string]$evidence.ResolvedDomain
        Forest                     = [string]$evidence.ResolvedForest
        DefaultNamingContext       = [string]$evidence.DefaultNamingContext
        ConfigurationNamingContext = [string]$evidence.ConfigurationNamingContext
        SchemaNamingContext        = [string]$evidence.SchemaNamingContext
        TlsMode                    = [string]$evidence.TlsMode
        AuthenticationMode         = [string]$evidence.AuthenticationMode
        Account                    = [string]$account
        ConnectionId               = $identity
    }
}
