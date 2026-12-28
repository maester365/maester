function Invoke-MtBackupRestRequest {
    <#
    .SYNOPSIS
    Internal: Sends one request of a REST catalogue entry (Azure Resource Manager, Microsoft Fabric or the Power Platform
    admin API) and returns the JSON text of the answer, for Backup-MtTenant.

    .DESCRIPTION
    Each endpoint is reached with the connection Connect-Maester -Service Azure made:

    - azureResourceManager: Invoke-AzRest, with the Az context's token, on the context's Resource Manager address.
    - fabric: the Microsoft Fabric admin API token and address in the session's Fabric connection.
    - powerPlatform: the Power Platform admin API (BAP) token and address in the session's Power Platform connection.

    A path that starts with / is joined to the endpoint's address; a full https address (a next page) is used as it is,
    but only on the endpoint's own host, so a token is never sent anywhere else.

    A 429 or 503 answer is retried up to four times, after the Retry-After the service gives (at most 60 seconds). Any
    other answer of 400 or more throws "<method> <path> failed with status <status> (<code>): <message>", which
    Get-MtBackupGraphError reads like a failed Graph request: a 401 or 403 is a forbidden gap.

    .EXAMPLE
    Invoke-MtBackupRestRequest -Endpoint fabric -Path '/v1/admin/tenantsettings'

    Returns the JSON text of the first page of the Fabric tenant settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The endpoint the catalogue entry names: azureResourceManager, fabric or powerPlatform.
        [Parameter(Mandatory)]
        [ValidateSet('azureResourceManager', 'fabric', 'powerPlatform')]
        [string] $Endpoint,

        # The path relative to the endpoint's address (with its query string), or the full address of a next page.
        [Parameter(Mandatory)]
        [string] $Path,

        # GET, or POST for an API that lists with a POST (Power Platform tenant settings).
        [Parameter()]
        [ValidateSet('GET', 'POST')]
        [string] $Method = 'GET'
    )

    $connection = Get-MtBackupRestConnection -Endpoint $Endpoint
    if (-not $connection.Connected) { throw "$Method $Path could not be sent: $($connection.Reason)" }
    $baseUri = [uri]$connection.BaseUri
    if ($Path -match '^https://') {
        $uri = [uri]$Path
        if ($uri.Host -ne $baseUri.Host) { throw "$Method $Path could not be sent: the next page is on $($uri.Host), not on $($baseUri.Host)." }
    } else {
        $uri = [uri]("$($connection.BaseUri.TrimEnd('/'))/$($Path.TrimStart('/'))")
    }

    for ($attempt = 1; ; $attempt++) {
        $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
        $status = 0
        $content = $null
        $retryAfter = $null
        try {
            if ($Endpoint -eq 'azureResourceManager') {
                $parameters = @{ Uri = $uri; Method = $Method; ErrorAction = 'Stop' }
                if ($Method -eq 'POST') { $parameters.Payload = '{}' }
                $response = Invoke-AzRest @parameters
                $status = [int]$response.StatusCode
                $content = [string]$response.Content
                if ($response.Headers -and $response.Headers.RetryAfter) { $retryAfter = $response.Headers.RetryAfter.Delta }
            } else {
                $parameters = @{
                    Uri = $uri; Method = $Method; Authentication = 'Bearer'; Token = $connection.Token
                    SkipHttpErrorCheck = $true; ErrorAction = 'Stop'
                }
                if ($Method -eq 'POST') { $parameters.Body = '{}'; $parameters.ContentType = 'application/json' }
                $response = Invoke-WebRequest @parameters
                $status = [int]$response.StatusCode
                $content = [string]$response.Content
                $header = $response.Headers['Retry-After']
                if ($header) { $seconds = 0; if ([int]::TryParse([string]@($header)[0], [ref]$seconds)) { $retryAfter = [timespan]::FromSeconds($seconds) } }
            }
        } finally {
            if ($requestClock) {
                Send-MtRunRequestEvent -Service $(switch ($Endpoint) { 'azureResourceManager' { 'Azure' } 'fabric' { 'Fabric' } default { 'PowerPlatform' } }) `
                    -Method $Method -Path $uri.AbsolutePath -Status $(if ($status) { $status }) -Failed:($status -eq 0 -or $status -ge 400) -Clock $requestClock
            }
        }

        if ($status -in 429, 503 -and $attempt -le 4) {
            $wait = if ($retryAfter) { $retryAfter } else { [timespan]::FromSeconds([math]::Pow(2, $attempt)) }
            if ($wait.TotalSeconds -gt 60) { $wait = [timespan]::FromSeconds(60) }
            Write-Verbose "Backup: $Method $($uri.AbsolutePath) answered $status. Retrying in $([int]$wait.TotalSeconds) s."
            Start-Sleep -Milliseconds ([int]$wait.TotalMilliseconds)
            continue
        }
        if ($status -ge 400) {
            # The service's own error code: Azure and the Power Platform send error.code, Fabric sends errorCode.
            $code = $null
            $message = $null
            try {
                $body = $content | ConvertFrom-Json -ErrorAction Stop
                if ($body.error) { $code = [string]$body.error.code; $message = [string]$body.error.message }
                elseif ($body.errorCode) { $code = [string]$body.errorCode; $message = [string]$body.message }
            } catch {
                $message = $content
            }
            if (-not $code) { $code = [string][System.Net.HttpStatusCode]$status }
            if ($message -and $message.Length -gt 300) { $message = $message.Substring(0, 300) }
            throw "$Method $($uri.AbsolutePath) failed with status $status ($code): $message"
        }
        return $content
    }
}
