function Send-MtRunRequestEvent {
    <#
    .SYNOPSIS
    Internal: Sends one request to a Microsoft service or GitHub to -OnEvent, as a request event.

    .DESCRIPTION
    Only what was asked and how it went: the method, the address without its host, the status and the time. The
    headers, the token, the body and the response are never part of an event, and paging tokens are cut from the
    address. Callers check $__MtSession.RunEvents first, so a run without -OnEvent does no work for this.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller only.')]
    [CmdletBinding()]
    param(
        # Graph, Azure, Exchange, GitHub or PowerPlatform.
        [Parameter(Mandatory)] [string] $Service,
        # The HTTP method, or PS for a cmdlet.
        [Parameter()] [string] $Method = 'GET',
        # The address of the request, or the name of the cmdlet.
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Path,
        # The HTTP status. 0 when there is none: a cmdlet, or no answer.
        [Parameter()] [int] $Status,
        # Runs since the request was sent. Not given for an answer from the cache.
        [Parameter()] [AllowNull()] [System.Diagnostics.Stopwatch] $Clock,
        # The request did not give an answer the caller can use.
        [Parameter()] [switch] $Failed,
        # The answer came from the cache of the session.
        [Parameter()] [switch] $FromCache,
        # Which retry this is; 0 for the first try.
        [Parameter()] [int] $Retry,
        # How many requests a batch holds.
        [Parameter()] [int] $BatchCount
    )

    $state = $__MtSession.RunEvents
    if (-not $state) { return }

    # For the checkpoint of a run: the requests of the running test that got no answer, or were refused. A retry that
    # got an answer takes the request off again. A 400 and a 404 are answers. Invoke-MtGraphRequest adds the requests
    # that were refused inside a batch, which answers 200 itself.
    if ($null -ne $state.FailedRequests) {
        if (-not $Failed -or $Status -in 400, 404) { $null = $state.FailedRequests.Remove("$Method $Path") }
        else { $null = $state.FailedRequests.Add("$Method $Path") }
    }
    $shown = $Path
    $scheme = $shown.IndexOf('://')
    if ($scheme -gt 0 -and $scheme -lt 6) {
        $slash = $shown.IndexOf('/', $scheme + 3)
        $shown = if ($slash -gt 0) { $shown.Substring($slash) } else { '' }
    }
    if ($shown.IndexOf('token', [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $shown = $shown -replace '(?i)((?:\$|%24)?\w*token)=[^&]*', '$1=...' }
    Send-MtRunEvent 'request' ([ordered]@{
            testId = $state.TestId; service = $Service; method = $Method.ToUpperInvariant(); path = $shown.TrimStart('/')
            status = $(if ($Status -gt 0) { $Status }); ok = -not $Failed.IsPresent
            ms = [int]$(if ($Clock) { $Clock.ElapsedMilliseconds })
            cached = $FromCache.IsPresent; retry = $Retry; batch = $BatchCount
        })
}
