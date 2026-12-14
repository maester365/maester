function Resolve-MtDnsOverHttpsTxtRecord {
    <#
    .SYNOPSIS
    Resolves TXT records through DNS over HTTPS.

    .DESCRIPTION
    Tries the same public Cloudflare DNS endpoints used by ScubaGear. Each endpoint is tried twice before moving to
    the next one. TXT chunks are joined without a separator, and the selected endpoint is returned with the result.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [ValidateRange(1, [int]::MaxValue)]
        [int]$MaxTries = 2
    )

    $servers = @('cloudflare-dns.com', '[2606:4700:4700::1111]', '1.1.1.1')
    $errors = [System.Collections.Generic.List[string]]::new()
    $receivedResponse = $false
    $encodedName = [uri]::EscapeDataString($Name)

    foreach ($server in $servers) {
        $endpoint = "https://$server/dns-query"
        for ($attempt = 1; $attempt -le $MaxTries; $attempt++) {
            try {
                $response = Invoke-RestMethod -Method Get `
                    -Uri "$endpoint`?name=$encodedName&type=TXT" `
                    -Headers @{ Accept = 'application/dns-json' } `
                    -TimeoutSec 5 `
                    -ErrorAction Stop
                $receivedResponse = $true

                if ([int]$response.Status -eq 0) {
                    $answers = [string[]]@(
                        $response.Answer |
                            Where-Object { $null -eq $_.type -or [int]$_.type -eq 16 } |
                            ForEach-Object {
                                $text = ([string]$_.data -replace '"\s*"', '').Trim('"')
                                $text
                            } |
                            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                    )
                    return [pscustomobject]@{
                        Name      = $Name
                        Status    = 'Success'
                        Answers   = $answers
                        Error     = $null
                        DataSource = 'DNS over HTTPS'
                        Endpoint  = $endpoint
                    }
                }

                if ([int]$response.Status -eq 3) {
                    return [pscustomobject]@{
                        Name       = $Name
                        Status     = 'NXDomain'
                        Answers    = [string[]]@()
                        Error      = $null
                        DataSource = 'DNS over HTTPS'
                        Endpoint   = $endpoint
                    }
                }

                $errors.Add("$endpoint returned DNS response code $($response.Status).")
            } catch {
                $errors.Add("$endpoint attempt $attempt failed: $($_.Exception.Message)")
            }
        }
    }

    $errorText = "DNS over HTTPS did not return a usable response for $Name."
    if ($errors.Count -gt 0) {
        $errorText += ' ' + ($errors -join ' ')
    }
    $status = if ($receivedResponse) {
        'Error'
    }
    else {
        'NotAvailable'
    }
    [pscustomobject]@{
        Name       = $Name
        Status     = $status
        Answers    = [string[]]@()
        Error      = $errorText
        DataSource = 'DNS over HTTPS'
        Endpoint   = $null
    }
}

function Resolve-MtDnsTxtRecord {
    <#
    .SYNOPSIS
    Returns the TXT records published at a DNS name, without filtering them.

    .DESCRIPTION
    Uses Resolve-DnsName on Windows and Resolve-Dns from the DnsClient-PS module on macOS and Linux. When the
    traditional query does not return TXT records, or when the traditional resolver is unavailable, it retries
    through DNS over HTTPS as ScubaGear's Invoke-RobustDnsTxt does. Each TXT record is returned as one string:
    a record that DNS splits into several character strings is joined back together with no separator.

    Status is one of:
    - Success: the query was answered. Answers holds the TXT records, and is empty when the name has none.
    - NXDomain: the name does not exist.
    - Error: the query failed. Error holds the message.
    - NotAvailable: no DNS resolver command is available on this platform. Error says which one is missing.

    DataSource names the transport that returned the final answer. AttemptedDataSources lists every transport used.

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
    $cacheKey = $Name.TrimEnd('.').ToLowerInvariant()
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
        Name                 = $Name
        Status               = 'Success'
        Answers              = [string[]]@()
        Error                = $null
        DataSource           = 'Traditional DNS'
        AttemptedDataSources = [string[]]@('Traditional DNS')
        Endpoint             = $null
    }

    if ($IsWindows) {
        $resolveSplat = @{
            Name        = $Name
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
        }
        catch {
            Write-Verbose "TXT lookup for $($Name) failed: $_"
            if ($_.FullyQualifiedErrorId -like 'DNS_ERROR_RCODE_NAME_ERROR*') {
                $result.Status = 'NXDomain'
            }
            elseif ($_.FullyQualifiedErrorId -notlike 'DNS_INFO_NO_RECORDS*') {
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
            Query       = $Name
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
            }
            else {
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

    if ($result.Answers.Count -eq 0) {
        $traditionalStatus = $result.Status
        $traditionalError = $result.Error
        $dohResult = Resolve-MtDnsOverHttpsTxtRecord -Name $Name
        $result.AttemptedDataSources = [string[]]@('Traditional DNS', 'DNS over HTTPS')

        if ($dohResult -and $dohResult.Status -in @('Success', 'NXDomain')) {
            $result.Status = $dohResult.Status
            $result.Answers = [string[]]@($dohResult.Answers)
            $result.Error = $dohResult.Error
            $result.DataSource = $dohResult.DataSource
            $result.Endpoint = $dohResult.Endpoint
        }
        else {
            $failureDetails = [System.Collections.Generic.List[string]]::new()
            if ($traditionalError) {
                $failureDetails.Add("Traditional DNS failed: $traditionalError")
            }
            elseif ($traditionalStatus -eq 'NXDomain') {
                $failureDetails.Add('Traditional DNS returned NXDomain.')
            }
            elseif ($traditionalStatus -eq 'Success') {
                $failureDetails.Add('Traditional DNS returned no TXT answers.')
            }
            if ($dohResult -and $dohResult.Error) {
                $failureDetails.Add($dohResult.Error)
            }

            $result.Status = if ($traditionalStatus -eq 'NotAvailable' -and $dohResult -and $dohResult.Status -eq 'NotAvailable') {
                'NotAvailable'
            }
            else {
                'Error'
            }
            $result.Error = $failureDetails -join ' '
            $result.DataSource = 'Traditional DNS and DNS over HTTPS'
            $result.Endpoint = $null
        }
    }

    if ($useSessionCache) {
        $__MtSession.DnsTxtCache[$cacheKey] = $result
    }

    return $result
}
