function Invoke-MtGraphRequestCache {
    <#
    .SYNOPSIS
    Enhanced version of Invoke-MgGraphRequest that supports caching.
    #>
    [CmdletBinding()]
    param(
        # Uri passed to Microsoft Graph. Relative uris are routed by the active Graph environment.
        [Parameter(Mandatory = $true)]
        [Uri] $Uri,
        # Cache key for this request. Defaults to the uri. Supply an endpoint qualified key when
        # $Uri is relative, so that cached entries cannot be shared across Graph environments.
        [Parameter(Mandatory = $false)]
        [string] $CacheKey,
        [Parameter(Mandatory = $false)]
        [string] $Method = 'GET',
        [Parameter(Mandatory = $false)]
        [string] $OutputType,
        [Parameter(Mandatory = $false)]
        [System.Collections.IDictionary] $Headers,
        # Specify if this request should skip cache and go directly to Graph.
        [Parameter(Mandatory = $false)]
        [switch] $DisableCache,
        [string] $Body
    )

    $results = $null
    # $Uri may be relative, and AbsoluteUri throws on a relative uri, so use the original string
    # for every comparison and fall back to it when no explicit cache key was supplied.
    $uriString = $Uri.OriginalString
    if ([string]::IsNullOrEmpty($CacheKey)) { $CacheKey = $uriString }

    if ($Method -eq 'GET') {
        $cacheKey = $CacheKey
        $isMethodGet = $true
    } elseif ($Method -eq 'POST' -and $uriString.EndsWith('security/runHuntingQuery')) {
        $cacheKey = $CacheKey + "_" + ($Body -replace '\s', '')
        $isXdrQuery = $true
    } else {
        $cacheKey = $CacheKey + "_" + ($Body -replace '\s', '')
        $isMethodGet = $false
   }

    $isBatch = $uriString.EndsWith('$batch')
    $isInCache = $__MtSession.GraphCache.ContainsKey($cacheKey)

    # A GET that Graph answered with 404 (Not Found) is remembered for the session, so the same missing object is
    # not looked up again by the next check that refers to it. The caller gets the error Graph gave the first time.
    $notFoundCache = if (!$DisableCache -and !$isBatch -and $isMethodGet) { Get-MtGraphNotFoundCache }
    if ($notFoundCache -and $notFoundCache.ContainsKey($cacheKey)) {
        Write-Verbose ("Using graph cache (not found): $($cacheKey)")
        if ($__MtSession.RunEvents) { Send-MtRunRequestEvent -Service Graph -Method $Method -Path $uriString -Status 404 -Failed -FromCache }
        $PSCmdlet.ThrowTerminatingError($notFoundCache[$cacheKey])
    }

    if (!$DisableCache -and !$isBatch -and $isInCache -and ($isMethodGet -or $isXdrQuery)) {
        # Don't read from cache for batch requests.
        Write-Verbose ("Using graph cache: $($cacheKey)")
        $results = $__MtSession.GraphCache[$cacheKey]
        if ($results -and $__MtSession.RunEvents) { Send-MtRunRequestEvent -Service Graph -Method $Method -Path $uriString -Status 200 -FromCache }
    }

    if (!$results) {
        Write-Verbose ("Invoking Graph: $($uriString)")
        Write-Verbose ([string]::IsNullOrEmpty($Body))

        # The Graph SDK already retries 429, 503 and 504. Retry 500 and 502 for requests that are safe to repeat.
        $maxRetries = 2
        $attempt = 0
        while ($true) {
            # Only a run with -OnEvent reports its requests.
            $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
            try {
                if ($Method -eq 'GET') {
                    $results = Invoke-MtGraphTransport -Method $Method -Uri $Uri -Headers $Headers -OutputType $OutputType # -Body $Body # Cannot use Body with GET in PS 5.1
                } else {
                    $results = Invoke-MtGraphTransport -Method $Method -Uri $Uri -Headers $Headers -OutputType $OutputType -Body $Body
                }
                if ($OutputType -eq 'Json') {
                    # The text of the response is split into the text of each object, so Invoke-MtGraphRequest can page,
                    # batch and cache it without parsing an object, and each object stays as Graph wrote it.
                    $results = ConvertFrom-MtGraphJsonResponse -Json ([string]$results) -Batch:$isBatch
                }
                if ($requestClock) { Send-MtRunRequestEvent -Service Graph -Method $Method -Path $uriString -Status 200 -Clock $requestClock -Retry $attempt -BatchCount $(if ($isBatch) { @($results.responses).Count }) }
                break
            } catch {
                $response = $_.Exception.Response
                $statusCode = if ($response) { [int]$response.StatusCode } else { 0 }
                if ($requestClock) { Send-MtRunRequestEvent -Service Graph -Method $Method -Path $uriString -Status $statusCode -Failed -Clock $requestClock -Retry $attempt }
                if ($null -ne $notFoundCache -and (Test-MtGraphNotFoundError -ErrorRecord $_)) {
                    $notFoundCache[$cacheKey] = $_
                }
                if ($attempt -ge $maxRetries -or !($isMethodGet -or $isXdrQuery) -or $statusCode -notin 500, 502) {
                    $PSCmdlet.ThrowTerminatingError($_)
                }
                $attempt++
                $delay = [Math]::Pow(2, $attempt)
                if ($response.Headers.RetryAfter.Delta) {
                    $delay = [Math]::Min($response.Headers.RetryAfter.Delta.TotalSeconds, 30)
                }
                Write-Verbose ("Graph returned $statusCode, retrying in $delay seconds ($attempt of $maxRetries): $($uriString)")
                Start-Sleep -Seconds $delay
            }
        }

        # A caller that asked to skip the cache skips it in both directions. Writing the response
        # anyway would leave an entry for the next caller to be served, which is what the switch is
        # there to avoid, and it is how nextLink pages ended up in the cache: the paging loop reads
        # them with the cache off precisely because a skip token is not always unique.
        if (!$DisableCache -and !$isBatch -and ($isMethodGet -or $isXdrQuery)) {
            # Update cache
            if ($isInCache) {
                $__MtSession.GraphCache[$cacheKey] = $results
            } else {
                $__MtSession.GraphCache.Add($cacheKey, $results)
            }
        }
    }
    return $results
}
