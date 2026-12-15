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

                $dnsStatus = 0
                if ($null -eq $response.Status -or -not [int]::TryParse([string]$response.Status, [ref]$dnsStatus)) {
                    $errors.Add("$endpoint returned an invalid DNS response status.")
                    continue
                }

                if ($dnsStatus -eq 0) {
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
                        Name       = $Name
                        Status     = 'Success'
                        Answers    = $answers
                        Error      = $null
                        DataSource = 'DNS over HTTPS'
                        Endpoint   = $endpoint
                    }
                }

                if ($dnsStatus -eq 3) {
                    return [pscustomobject]@{
                        Name       = $Name
                        Status     = 'NXDomain'
                        Answers    = [string[]]@()
                        Error      = $null
                        DataSource = 'DNS over HTTPS'
                        Endpoint   = $endpoint
                    }
                }

                $errors.Add("$endpoint returned DNS response code $dnsStatus.")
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
