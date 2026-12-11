function Get-MtGraphFixtureErrorBody {
    <#
    .SYNOPSIS
    Internal: Returns the JSON body of the error response in an error that Invoke-MgGraphRequest threw.

    .DESCRIPTION
    Graph recording stores a 4xx response with its body, because checks read the error code and the message from
    it. The Graph SDK does not hand the body over on its own. The ErrorDetails of its error is the whole response
    as text: the request, the status line, the headers, an empty line and the body.

        GET https://graph.microsoft.com/v1.0/groups/00000000-0000-0000-0000-000000000001
        HTTP/2.0 404 Not Found
        x-ms-ags-diagnostic: {"ServerInfo":{"DataCenter":"Australia East"}}
        Content-Type: application/json

        {"error":{"code":"Request_ResourceNotFound","message":"Resource does not exist."}}

    A header can hold JSON of its own, so the body is not everything from the first brace to the last. The body is
    looked for in these places, and the first that holds a JSON object is returned:

      1. ErrorDetails as a whole, for an error that carries only the body
      2. what follows the first empty line of ErrorDetails, where the headers end
      3. the content of the response on the exception
      4. as a last resort, the text from any brace to the last one, in ErrorDetails and in the exception's
         message. Only an object with an "error" member is taken from there, so that the JSON of a header is
         never mistaken for the body.

    Returns nothing when the response has no JSON body.

    .EXAMPLE
    try { Invoke-MgGraphRequest -Uri 'v1.0/groups/00000000-0000-0000-0000-000000000001' } catch { Get-MtGraphFixtureErrorBody -ErrorRecord $_ }

    Returns the error body Graph sent, as a JsonObject.
    #>
    [CmdletBinding()]
    [OutputType([System.Text.Json.Nodes.JsonObject])]
    param(
        # The error that Invoke-MgGraphRequest threw.
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    # A JsonObject is a collection. The comma here, and WriteObject below, keep PowerShell from unrolling it into
    # its members.
    $parse = {
        param([string] $text)
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        $text = $text.Trim()
        if (-not $text.StartsWith('{')) { return $null }
        try {
            $node = [System.Text.Json.Nodes.JsonNode]::Parse($text)
            if ($node -is [System.Text.Json.Nodes.JsonObject]) { return , $node }
        } catch {
            Write-Debug "Not a JSON error body: $_"
        }
        return $null
    }

    $details = if ($ErrorRecord.ErrorDetails) { [string]$ErrorRecord.ErrorDetails.Message } else { $null }

    $body = & $parse $details
    if ($null -ne $body) { $PSCmdlet.WriteObject($body, $false); return }

    if ($details) {
        $parts = $details -split '\r?\n\r?\n', 2
        if ($parts.Count -eq 2) {
            $body = & $parse $parts[1]
            if ($null -ne $body) { $PSCmdlet.WriteObject($body, $false); return }
        }
    }

    $response = $ErrorRecord.Exception.Response
    if ($response -is [System.Net.Http.HttpResponseMessage] -and $null -ne $response.Content) {
        try {
            $body = & $parse ($response.Content.ReadAsStringAsync().GetAwaiter().GetResult())
            if ($null -ne $body) { $PSCmdlet.WriteObject($body, $false); return }
        } catch {
            Write-Debug "The content of the error response could not be read: $_"
        }
    }

    foreach ($text in @($details, $ErrorRecord.Exception.Message)) {
        if (-not $text) { continue }
        $end = $text.LastIndexOf('}')
        $start = $text.IndexOf('{')
        $tries = 0
        # A response has a handful of braces before its body; the limit only keeps an odd text from costing time.
        while ($start -ge 0 -and $start -lt $end -and $tries -lt 200) {
            $body = & $parse $text.Substring($start, $end - $start + 1)
            if ($null -ne $body -and $null -ne $body['error']) { $PSCmdlet.WriteObject($body, $false); return }
            $start = $text.IndexOf('{', $start + 1)
            $tries++
        }
    }
}
