function Test-MtGraphUnavailableError {
    <#
    .SYNOPSIS
    Internal: Returns whether a Microsoft Graph ErrorRecord means the endpoint can't be read by this caller.

    .DESCRIPTION
    True for 400 Bad Request, 401 Unauthorized, 403 Forbidden and 404 Not Found: the caller lacks a role or
    permission, or the endpoint does not exist in this cloud or API version, as happens with a preview endpoint.
    False for throttling, server errors and anything else, which a caller should still treat as a failure.
    Checks the response status code in its enum, string and integer forms on the exception and its inner exception,
    then falls back to the status in the message, the same way Test-MtGraphNotFoundError does.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The ErrorRecord caught from a Graph request.
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $unavailable = 'BadRequest', '400', 'Unauthorized', '401', 'Forbidden', '403', 'NotFound', '404'
    $exceptions = @($ErrorRecord.Exception, $ErrorRecord.Exception.InnerException) | Where-Object { $null -ne $_ }
    $statusCodes = foreach ($exception in $exceptions) {
        if ($exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) { $exception.Response.StatusCode }
        if ($exception.PSObject.Properties['StatusCode']) { $exception.StatusCode }
    }
    $statusCodes = @($statusCodes | Where-Object { $null -ne $_ })
    if ($statusCodes.Count -gt 0) {
        # Compared as text: an enum becomes 'Forbidden', an integer '403'.
        return [bool]($statusCodes | Where-Object { "$_" -in $unavailable -or ($_ -is [System.Enum] -and "$([int]$_)" -in $unavailable) })
    }

    $text = (@($ErrorRecord.ErrorDetails.Message) + @($exceptions | ForEach-Object Message)) -join "`n"
    return $text -match '\((Bad ?Request|Unauthorized|Forbidden|Not ?Found)\)|\b(400|401|403|404) \(?(Bad ?Request|Unauthorized|Forbidden|Not ?Found)\b|\b(Authorization_RequestDenied|Request_ResourceNotFound|ResourceNotFound|AccessDenied)\b'
}
