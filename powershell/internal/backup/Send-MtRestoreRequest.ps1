function Send-MtRestoreRequest {
    <#
    .SYNOPSIS
    Internal: Sends one write request of a restore to Microsoft Graph and returns its status and body, never throwing for
    an HTTP error.

    .DESCRIPTION
    The restore runner (MtRestoreRunner) calls this for each request of a step. The request goes through
    Invoke-MtGraphTransport, so Graph record and replay see it like any other request, and is never cached. An error
    Graph returns is turned into an MtRestoreResponse with its status and error body, so the runner can journal it and
    decide whether to retry.

    .EXAMPLE
    Send-MtRestoreRequest -Method PATCH -Path '/identity/conditionalAccess/policies/fa4efa4e-0000-4000-8000-00000000c001' -Body '{"state":"disabled"}' -ApiVersion beta

    Sends the PATCH and returns the response.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The HTTP method.
        [Parameter(Mandatory)]
        [string] $Method,

        # The path, relative to the API version, such as /groups/{id}.
        [Parameter(Mandatory)]
        [string] $Path,

        # The JSON body, or nothing.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Body,

        # beta or v1.0.
        [Parameter(Mandatory)]
        [ValidateSet('beta', 'v1.0')]
        [string] $ApiVersion
    )

    $response = [Maester.Engine.Backup.Restore.MtRestoreResponse]::new()
    $request = @{ Method = $Method; Uri = "$ApiVersion/$($Path.TrimStart('/'))"; OutputType = 'Json' }
    if (-not [string]::IsNullOrEmpty($Body)) {
        $request.Body = $Body
        $request.Headers = @{ 'Content-Type' = 'application/json' }
    }
    try {
        $result = Invoke-MtGraphTransport @request
        $response.Status = if ($Method -eq 'POST') { 201 } else { 204 }
        if ($null -ne $result -and "$result".Trim()) {
            $response.Status = 200
            $response.Body = [string]$result
        }
    } catch {
        $info = Get-MtBackupGraphError -ErrorRecord $_
        $response.Status = [int]$info.Status
        $text = [string]$_.ErrorDetails.Message
        if (-not $text) { $text = $info.Text }
        # The error body is the JSON object that holds "error"; the text before it can hold other JSON (response headers).
        $start = $text.IndexOf('{"error"')
        $response.Body = if ($start -ge 0) { $text.Substring($start) } else {
            [ordered]@{ error = [ordered]@{ code = $info.Code; message = $info.Detail } } | ConvertTo-Json -Compress
        }
        $retryAfter = 0
        foreach ($exception in @($_.Exception, $_.Exception.InnerException) | Where-Object { $_ }) {
            if ($exception.PSObject.Properties['Response'] -and $exception.Response -and $exception.Response.Headers.RetryAfter.Delta) {
                $retryAfter = [int]$exception.Response.Headers.RetryAfter.Delta.TotalSeconds
            }
        }
        $response.RetryAfterSeconds = $retryAfter
    }
    # Invoke-MtRestoreEval keeps a transcript of the writes a restore sends, to turn them into mock data.
    if ($null -ne $script:MtRestoreEvalTranscript) {
        $script:MtRestoreEvalTranscript.Add([pscustomobject]@{
                Method = $Method; Path = $Path; Body = $Body; ApiVersion = $ApiVersion; Status = $response.Status; Response = $response.Body
            })
    }
    return $response
}
