function Get-MtAdPkiPublicationContent {
    [CmdletBinding()]
    [OutputType([byte[]], [object[]])]
    param(
        [Parameter(Mandatory)] [object] $Publication,
        [ValidateRange(1, 60)] [int] $MaximumRequestSeconds = 10
    )

    $state = Get-MtADDomainState -Categories Configuration
    if (-not $state -or -not $state.ProtocolEvidence) { throw 'Authenticated Active Directory protocol evidence is unavailable.' }
    $uri = [uri]$Publication.Uri
    $evidence = $state.ProtocolEvidence
    if ($uri.Host -and $uri.Host -ine $evidence.ResolvedServer) { throw [NotSupportedException]::new('The LDAP URL names a server outside the connected AD target. Its reachability must be measured from a connection explicitly pinned to that server.') }
    $dn = [uri]::UnescapeDataString($uri.AbsolutePath.TrimStart('/'))
    $partition = $state.RootDSE.ConfigurationNamingContext
    $publicPkiBase = "CN=Public Key Services,CN=Services,$partition"
    if (-not $dn.EndsWith(",$publicPkiBase", [StringComparison]::OrdinalIgnoreCase)) { throw 'LDAP publication probes are restricted to the connected forest public PKI container.' }
    $parts = $uri.Query.TrimStart('?').Split('?')
    $attribute = switch ($Publication.Kind) { 'Aia' { 'cACertificate' } 'DeltaCrl' { 'deltaRevocationList' } default { 'certificateRevocationList' } }
    if ($parts.Count -gt 0 -and $parts[0] -and ($parts[0] -replace ';binary$', '') -ine $attribute) { throw 'LDAP URL attributes do not match the expected public PKI object.' }
    if ($parts.Count -gt 1 -and $parts[1] -and $parts[1] -ne 'base') { throw [NotSupportedException]::new('Only base-scope LDAP publication URLs are supported.') }
    $filter = if ($parts.Count -gt 2 -and $parts[2]) { [uri]::UnescapeDataString($parts[2]) } else { '(objectClass=*)' }
    if (-not $filter.StartsWith('(')) { $filter = "($filter)" }
    if ($filter.Length -gt 1024) { throw 'The LDAP publication filter is too long.' }
    $port = if ($uri.Port -gt 0) { $uri.Port } elseif ($uri.Scheme -eq 'ldaps') { 636 } else { 389 }
    if (($uri.Scheme -eq 'ldap' -and $port -ne 389) -or ($uri.Scheme -eq 'ldaps' -and $port -ne 636)) { throw [NotSupportedException]::new('Only standard LDAP/LDAPS publication ports are supported.') }
    $options = @{ Server = $evidence.ResolvedServer; Port = $port; AuthType = $evidence.AuthenticationMode }
    if ($uri.Scheme -eq 'ldap') { $options.UseStartTls = $true }
    if ($__MtSession.ADCredential) { $options.Credential = $__MtSession.ADCredential }
    # Keep server certificate validation enabled. This probe never forwards credentials to a foreign host.
    $connection = New-MtLdapConnection @options
    try {
        $connection.Timeout = [timespan]::FromSeconds($MaximumRequestSeconds)
        $objects = @(Invoke-MtLdapSearch -Connection $connection -SearchBase $dn -Scope Base -Filter $filter -Attributes @($attribute) -PageSize 0)
        if ($objects.Count -ne 1) { throw 'The LDAP publication URL did not return exactly one object.' }
        $raw = Get-MtPkiProperty $objects[0] $attribute
        if ($null -eq $raw -or @($raw).Count -eq 0) { throw 'The LDAP publication object has no public certificate or CRL value.' }
        if ($raw -is [byte[]] -or ($raw -is [array] -and $raw[0] -is [byte])) { return ,([byte[]]$raw) }
        if (@($raw).Count -ne 1) { throw [NotSupportedException]::new('Multiple LDAP publication values require separate per-version validation.') }
        return ,([byte[]]$raw[0])
    } finally { $connection.Dispose() }
}
