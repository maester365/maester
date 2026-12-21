function Get-AdsecLdapContext {
    <#
    .SYNOPSIS
    Returns the pack's LDAP context: the open connection Connect-AdsecLdap made, the server, the account
    it signed in as, the naming contexts and the domain and forest root SIDs.

    .DESCRIPTION
    Returns $null when ADSEC.Ldap is not connected. Tests declare Service = 'ADSEC.Ldap', so the engine
    skips them before that can happen.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $context = Get-MtConnectionState
    if ($context -and $context.Connection) { return $context }
    return $null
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
    $key = if ($context) { '{0}|{1}' -f $context.Server, $context.ConnectedAt.Ticks } else { '' }
    $run = try { (Get-MtSession -Verbose:$false)['MaesterConfig'] } catch { $null }
    if (-not $script:AdsecCache -or $script:AdsecCache.Key -ne $key -or
        ($null -ne $run -and -not [object]::ReferenceEquals($script:AdsecCache.Run, $run))) {
        $script:AdsecCache = @{ Key = $key; Run = $run; Items = @{} }
    }
    return $script:AdsecCache.Items
}
