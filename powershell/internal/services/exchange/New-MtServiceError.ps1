function New-MtServiceError {
    <#
    .SYNOPSIS
    Builds the error for a failed Exchange Online or Security & Compliance REST call, with the service's own
    message.

    .DESCRIPTION
    The admin API wraps the cmdlet's error in an OData error. Its details carry the cmdlet's own exception type
    and message ("<id>|<type>|<message>"); without them the deepest inner exception says the most. The
    exception's Data carries the status code, the outer error code and, as the module does, the server
    exception's type name (RemoteException.TypeName). Response.StatusCode carries the HTTP status.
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
    $typeName = $null
    try {
        $err = ($Content | ConvertFrom-Json -Depth 20 -ErrorAction Stop).error
        $code = [string]$err.code
        $message = [string]$err.message
        # The cmdlet's own error comes in details as "<id>|<exception type>|<message>".
        $detail = @($err.details | Where-Object { [string]$_.message -match '^[^|]*\|[^|]+\|' }) | Select-Object -First 1
        if ($detail) {
            $parts = ([string]$detail.message).Split('|', 3)
            $typeName = $parts[1]
            $message = $parts[2]
        } else {
            # Otherwise the deepest exception that says more than its type name.
            $inner = $err.innererror
            while ($inner) {
                if ($inner.message -and [string]$inner.message -notlike 'Exception of type *') {
                    $message = [string]$inner.message
                    if ($inner.type) { $typeName = [string]$inner.type }
                }
                $inner = if ($inner.internalexception) { $inner.internalexception } else { $inner.innererror }
            }
        }
    } catch {
        $message = $null
    }
    if ([string]::IsNullOrWhiteSpace($message)) { $message = "HTTP $StatusCode" }

    $exception = [System.InvalidOperationException]::new("$Command failed over REST ($StatusCode): $message")
    $exception.Data['StatusCode'] = $StatusCode
    $exception.Data['ErrorCode'] = $code
    # The same shapes the module's errors have, so checks that read them handle both: the server exception's
    # type name, and the HTTP status.
    if ($typeName) { $exception.Data['RemoteException'] = [pscustomobject]@{ TypeName = $typeName } }
    $exception | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = $StatusCode })
    return $exception
}
