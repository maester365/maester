function Resolve-AdsecSid {
    <#
    .SYNOPSIS
    Returns a readable name for a SID: the account's name in the connected domain, a well-known name,
    or the SID itself when neither is found. Results are cached for the session.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [System.Security.Principal.SecurityIdentifier] $Sid
    )

    begin {
        $cache = Get-AdsecSessionCache
        if (-not $cache.ContainsKey('SidNames')) { $cache['SidNames'] = @{} }
        $names = $cache['SidNames']
        $wellKnown = @{
            'S-1-1-0'      = 'Everyone'
            'S-1-5-7'      = 'ANONYMOUS LOGON'
            'S-1-5-9'      = 'Enterprise Domain Controllers'
            'S-1-5-10'     = 'SELF'
            'S-1-5-11'     = 'Authenticated Users'
            'S-1-5-18'     = 'SYSTEM'
            'S-1-3-0'      = 'CREATOR OWNER'
            'S-1-5-32-544' = 'BUILTIN\Administrators'
            'S-1-5-32-545' = 'BUILTIN\Users'
            'S-1-5-32-548' = 'BUILTIN\Account Operators'
            'S-1-5-32-549' = 'BUILTIN\Server Operators'
            'S-1-5-32-550' = 'BUILTIN\Print Operators'
            'S-1-5-32-551' = 'BUILTIN\Backup Operators'
            'S-1-5-32-554' = 'BUILTIN\Pre-Windows 2000 Compatible Access'
        }
    }

    process {
        $key = $Sid.Value
        if ($names.ContainsKey($key)) { return $names[$key] }

        $name = $wellKnown[$key]
        if (-not $name) {
            $context = Get-AdsecLdapContext
            if ($context) {
                try {
                    $entry = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(objectSid=$key)" -Attributes 'sAMAccountName' | Select-Object -First 1
                    if ($entry -and $entry.sAMAccountName) { $name = $entry.sAMAccountName }
                } catch {
                    Write-Verbose "Could not resolve $key in the domain: $_"
                }
            }
        }
        if (-not $name) { $name = $key }
        $names[$key] = $name
        return $name
    }
}
