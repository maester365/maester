function Invoke-MtPowerPlatformRequest {
    <#
    .SYNOPSIS
    Calls the Power Platform admin (Business Application Platform) API.

    .DESCRIPTION
    Uses the Power Platform connection established by Connect-Maester and calls the endpoint for the signed-in cloud.
    Collection responses that carry a nextLink are followed and combined into one value array.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # Path and query of the request, relative to the Power Platform admin API host.
        [Parameter(Mandatory)]
        [string] $RelativeUri,

        # HTTP method of the request.
        [ValidateSet('Get', 'Post')]
        [string] $Method = 'Get'
    )

    $connection = $__MtSession.PowerPlatformConnection
    if ($null -eq $connection -or -not $connection.Connected -or -not $connection.AccessToken) {
        $detail = if ($connection -and $connection.FailureReason) { " $($connection.FailureReason)" } else { '' }
        throw "No Power Platform connection-held token is available.$detail Run Connect-Maester -Service Azure and retry."
    }
    if ($connection.ExpiresOn -and [datetimeoffset]$connection.ExpiresOn -le [datetimeoffset]::UtcNow) {
        throw 'The connection-held Power Platform access token has expired. Run Connect-Maester -Service Azure and retry.'
    }
    if ([string]::IsNullOrWhiteSpace($connection.ApiBaseUri)) {
        throw 'The Power Platform connection did not retain an API endpoint. Run Connect-Maester -Service Azure and retry.'
    }

    Assert-MtPowerPlatformTenant

    $requestUri = "$($connection.ApiBaseUri)$RelativeUri"
    $values = [System.Collections.Generic.List[object]]::new()
    while (-not [string]::IsNullOrEmpty($requestUri)) {
        $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
        $answered = $false
        try {
            $response = Invoke-RestMethod -Method $Method `
                -Uri $requestUri `
                -Authentication Bearer `
                -Token $connection.AccessToken `
                -ContentType 'application/json' `
                -ErrorAction Stop
            $answered = $true
        } finally {
            if ($requestClock) { Send-MtRunRequestEvent -Service PowerPlatform -Method $Method -Path $requestUri -Status $(if ($answered) { 200 }) -Failed:(-not $answered) -Clock $requestClock }
        }

        if ($null -eq $response -or $response -is [string] -or $null -eq $response.PSObject.Properties['value']) {
            return $response
        }

        foreach ($value in @($response.value)) {
            if ($null -ne $value) {
                $values.Add($value)
            }
        }

        $nextLink = $response.PSObject.Properties['nextLink']
        if ($null -eq $nextLink) {
            $requestUri = $null
        }
        else {
            $requestUri = $nextLink.Value
        }
    }

    return [pscustomobject]@{ value = $values.ToArray() }
}
