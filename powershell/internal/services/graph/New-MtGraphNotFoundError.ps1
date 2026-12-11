function New-MtGraphNotFoundError {
    <#
    .SYNOPSIS
    Internal: Builds the error a single Graph request throws for an object that a batch reported as 404 (Not Found).

    .DESCRIPTION
    Invoke-MtGraphRequest remembers a request that Graph answered with 404 inside a batch, and answers a later
    single request for the same object with this error instead of a call to Graph.

    The error is shaped like the one Invoke-MgGraphRequest throws, because checks tell a missing object apart in
    several ways: by $_.Exception.Response.StatusCode, by "Not Found" in the exception message, by "404 Not Found"
    in the error text, and with Test-MtGraphNotFoundError. All of them take the same branch as against Graph.

    .EXAMPLE
    New-MtGraphNotFoundError -Uri 'users/00000000-0000-0000-0000-000000000000' -Body $response.body

    Returns the ErrorRecord to throw for a user that a batch reported as missing.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an object in memory, changes no state.')]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        # The request that was answered with 404, as it was sent in the batch.
        [Parameter(Mandatory)]
        [string] $Uri,

        # The error body Graph returned for the request in the batch.
        [Parameter()]
        [AllowNull()]
        [object] $Body
    )

    $bodyText = if ($null -eq $Body) { $null } elseif ($Body -is [string]) { $Body } else { ConvertTo-Json -InputObject $Body -Depth 10 -Compress }

    $statusCode = [System.Net.HttpStatusCode]::NotFound
    $response = [System.Net.Http.HttpResponseMessage]::new($statusCode)
    if ($bodyText) { $response.Content = [System.Net.Http.StringContent]::new($bodyText, [System.Text.Encoding]::UTF8, 'application/json') }

    # The message of the Graph SDK for a 404.
    $message = 'Response status code does not indicate success: NotFound (Not Found).'
    $sdkException = 'Microsoft.Graph.PowerShell.Authentication.Helpers.HttpResponseException' -as [type]
    $exception = if ($sdkException) {
        $sdkException::new($message, $response)
    } else {
        # The Graph SDK is not loaded: an exception that carries the same status code and response.
        $fallback = [System.Net.Http.HttpRequestException]::new($message, $null, $statusCode)
        $fallback | Add-Member -MemberType NoteProperty -Name Response -Value $response -PassThru
    }

    $record = [System.Management.Automation.ErrorRecord]::new($exception, 'MtGraphRequestNotFound', [System.Management.Automation.ErrorCategory]::ObjectNotFound, $Uri)
    # The error text of the Graph SDK: the request, the status line and the error body.
    $details = "GET $Uri`nHTTP/1.1 404 Not Found"
    if ($bodyText) { $details += "`n`n$bodyText" }
    $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new($details)
    return $record
}
