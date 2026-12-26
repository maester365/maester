function New-MtServiceError {
    <#
    .SYNOPSIS
    Builds the error for a failed Exchange Online or Security & Compliance REST call, with the service's own
    message.

    .DESCRIPTION
    The admin API wraps the cmdlet's error in an OData error. The message of the innermost error is the one
    the cmdlet would have written, so it is the one shown. The exception's Data carries the status code and
    the outer error code, which the caller uses to decide whether the module can answer instead.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an object only.')]
    [CmdletBinding()]
    [OutputType([System.InvalidOperationException])]
    param(
        [Parameter(Mandatory)] [string] $Command,
        [Parameter(Mandatory)] [int] $StatusCode,
        [Parameter()] [AllowEmptyString()] [string] $Content
    )

    $code = $null
    $message = $null
    try {
        $err = ($Content | ConvertFrom-Json -Depth 20 -ErrorAction Stop).error
        $code = [string]$err.code
        $message = [string]$err.message
        $inner = $err.innererror
        while ($inner) {
            if ($inner.message) { $message = [string]$inner.message }
            $inner = $inner.innererror
        }
    } catch {
        $message = $null
    }
    if ([string]::IsNullOrWhiteSpace($message)) { $message = "HTTP $StatusCode" }

    $exception = [System.InvalidOperationException]::new("$Command failed over REST ($StatusCode): $message")
    $exception.Data['StatusCode'] = $StatusCode
    $exception.Data['ErrorCode'] = $code
    return $exception
}
