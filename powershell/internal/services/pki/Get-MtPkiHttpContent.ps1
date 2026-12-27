function Get-MtPkiHttpContent {
    [CmdletBinding()]
    [OutputType([byte[]], [object[]])]
    param(
        [Parameter(Mandatory)] [uri] $Uri,
        [ValidateRange(1, 60)] [int] $MaximumSeconds = 10,
        [ValidateRange(1024, 10485760)] [int] $MaximumBytes = 1048576
    )

    if ($Uri.Scheme -notin 'http', 'https' -or $Uri.UserInfo -or $Uri.Fragment) { throw 'Only HTTP(S) publication URLs without embedded credentials or fragments are supported.' }
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $cancel = [Threading.CancellationTokenSource]::new([timespan]::FromSeconds($MaximumSeconds))
    $response = $null
    $stream = $null
    $memory = [IO.MemoryStream]::new()
    try {
        $response = $client.GetAsync($Uri, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $cancel.Token).GetAwaiter().GetResult()
        if ($response.StatusCode -ne [Net.HttpStatusCode]::OK) { throw "Publication endpoint returned HTTP $([int]$response.StatusCode); redirects are not followed." }
        if ($response.Content.Headers.ContentLength -gt $MaximumBytes) { throw 'Publication response exceeds MaximumResponseBytes.' }
        $stream = $response.Content.ReadAsStreamAsync($cancel.Token).GetAwaiter().GetResult()
        $buffer = [byte[]]::new(8192)
        do {
            $count = $stream.ReadAsync($buffer, 0, $buffer.Length, $cancel.Token).GetAwaiter().GetResult()
            if ($memory.Length + $count -gt $MaximumBytes) { throw 'Publication response exceeds MaximumResponseBytes.' }
            $memory.Write($buffer, 0, $count)
        } while ($count -gt 0)
        if ($memory.Length -eq 0) { throw 'Publication endpoint returned an empty body.' }
        return ,$memory.ToArray()
    } finally {
        if ($stream) { $stream.Dispose() }
        if ($response) { $response.Dispose() }
        $memory.Dispose()
        $cancel.Dispose()
        $client.Dispose()
    }
}
