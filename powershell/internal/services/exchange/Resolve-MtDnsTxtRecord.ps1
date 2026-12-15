function Resolve-MtDnsTxtRecord {
    <#
    .SYNOPSIS
    Returns the TXT records published at a DNS name, without filtering them.

    .DESCRIPTION
    Uses Resolve-DnsName on Windows and Resolve-Dns from the DnsClient-PS module on macOS and Linux. Each TXT
    record is returned as one string: a record that DNS splits into several character strings is joined back
    together with no separator, as ScubaGear's Invoke-RobustDnsTxt does.

    Status is one of:
    - Success: the query was answered. Answers holds the TXT records, and is empty when the name has none.
    - NXDomain: the name does not exist.
    - Error: the query failed. Error holds the message.
    - NotAvailable: no DNS resolver command is available on this platform. Error says which one is missing.

    .PARAMETER Name
    The DNS name to query, for example _dmarc.contoso.com.

    .PARAMETER DnsServerIpAddress
    The DNS server to query. Lookups that use a custom server are not read from or written to the session cache.

    .PARAMETER QuickTimeout
    Uses a shorter timeout for the lookup. Lookups that use this option are not session-cached.

    .PARAMETER NoHostsFile
    Ignores the hosts file. Lookups that use this option are not session-cached.

    .EXAMPLE
    Resolve-MtDnsTxtRecord -Name '_dmarc.contoso.com'

    Returns the TXT records published at _dmarc.contoso.com.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [ipaddress]$DnsServerIpAddress,

        [switch]$QuickTimeout,

        [switch]$NoHostsFile
    )

    $useSessionCache = $null -eq $DnsServerIpAddress -and -not $QuickTimeout -and -not $NoHostsFile
    $cacheKey = $Name.ToLowerInvariant()
    $queryName = "$($Name.TrimEnd('.'))."
    if ($useSessionCache) {
        if ($__MtSession.DnsTxtCache -isnot [System.Collections.IDictionary]) {
            $__MtSession.DnsTxtCache = @{}
        }
        if ($__MtSession.DnsTxtCache.Contains($cacheKey)) {
            Write-Verbose "TXT lookup for $Name exists in the session cache."
            return $__MtSession.DnsTxtCache[$cacheKey]
        }
    }

    $result = [pscustomobject]@{
        Name    = $Name
        Status  = 'Success'
        Answers = [string[]]@()
        Error   = $null
    }

    if ($IsWindows) {
        $resolveSplat = @{
            Name        = $queryName
            Type        = 'TXT'
            ErrorAction = 'Stop'
        }
        if ($null -ne $DnsServerIpAddress) {
            $resolveSplat.Server = $DnsServerIpAddress
        }
        if ($QuickTimeout) {
            $resolveSplat.QuickTimeout = $true
        }
        if ($NoHostsFile) {
            $resolveSplat.NoHostsFile = $true
        }

        try {
            $response = Resolve-DnsName @resolveSplat
            $result.Answers = [string[]]@($response |
                    Where-Object { (-not $_.Section -or $_.Section -eq 'Answer') -and $_.Type -eq 'TXT' } |
                    ForEach-Object { $_.Strings -join '' })
        } catch [System.Management.Automation.CommandNotFoundException] {
            $result.Status = 'NotAvailable'
            $result.Error = 'Unsupported platform, Resolve-DnsName not available'
        } catch {
            Write-Verbose "TXT lookup for $($Name) failed: $_"
            if ($_.FullyQualifiedErrorId -like 'DNS_ERROR_RCODE_NAME_ERROR*') {
                $result.Status = 'NXDomain'
            } elseif ($_.FullyQualifiedErrorId -notlike 'DNS_INFO_NO_RECORDS*') {
                $result.Status = 'Error'
                $result.Error = "$_"
            }
        }
    }
    elseif (-not (Test-MtDnsClientAvailable)) {
        Write-Verbose 'For non-Windows platforms, please install the DnsClient-PS module: Install-Module DnsClient-PS -Scope CurrentUser'
        $result.Status = 'NotAvailable'
        $result.Error = 'Missing dependency, Resolve-Dns not available'
    }
    else {
        $resolveSplat = @{
            Query       = $queryName
            QueryType   = 'TXT'
            ErrorAction = 'Stop'
        }
        if ($null -ne $DnsServerIpAddress) {
            $resolveSplat.NameServer = $DnsServerIpAddress
        }

        try {
            $response = Resolve-Dns @resolveSplat
            if ($response.HasError) {
                if ("$($response.Header.ResponseCode)" -eq 'NotExistentDomain') {
                    $result.Status = 'NXDomain'
                }
                else {
                    $result.Status = 'Error'
                    $result.Error = $response.ErrorMessage
                }
            } else {
                $result.Answers = [string[]]@($response.Answers | Where-Object { "$($_.RecordType)" -eq 'TXT' } | ForEach-Object { $_.Text -join '' })
            }
        } catch {
            Write-Verbose "TXT lookup for $($Name) failed: $_"
            if ($_.FullyQualifiedErrorId -notlike 'DNS_INFO_NO_RECORDS*') {
                $result.Status = 'Error'
                $result.Error = "$_"
            }
        }
    }

    if ($useSessionCache) {
        $__MtSession.DnsTxtCache[$cacheKey] = $result
    }

    return $result
}
