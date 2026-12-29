function Invoke-MtGraphRequest {
    <#
    .SYNOPSIS
    Enhanced version of Invoke-MgGraphRequest that supports paging, batching and caching.

    .Description
    The version of Invoke-Graph request supports
    * Filter, Select and Unique IDs as parameters
    * Automatic paging if Graph returns a nextLink
    * Batching of requests to Graph if multiple requests are piped through
    * Caching of results for the duration of the session
    * Ability to skip cache and go directly to Graph
    * Specify consistency level as a parameter

    Requests in a batch are cached one by one, like single requests. A request whose response is already in the
    cache is answered from it and left out of the batch, and results are returned in the order they were asked for.

    A GET request that Graph answers with 404 (Not Found) is remembered for the session, alone or in a batch, so the
    same missing object is not looked up again. Use Clear-MtGraphCache or -DisableCache to ask Graph again.

    In a batch, a request that Graph throttles (429, 503 or 504) or leaves out of its answer is sent again, after
    the wait Graph asks for, up to three times. A request for an object that does not exist (404) returns nothing.
    Any other failed request in the batch, and a request Graph never answers, throws an error.

    .Example
    Invoke-MtGraph -RelativeUri "users" -Filter "displayName eq 'John Doe'" -Select "displayName"

    Get all users with a display name of "John Doe" and return the first 10 results.

    .Example
    $link = $null
    $groups = Invoke-MtGraphRequest -RelativeUri 'groups/delta' -Select 'displayName', 'members' -OutputType Json -DeltaLink ([ref] $link)

    Reads every group with its members (members@delta) through a delta query, following every page, and keeps the
    delta link of the last page in $link, to read only what changed later.

    .Example
    Invoke-MtGraphRequest -RelativeUri "identity/conditionalAccess/policies" -OutputType Json

    Returns the JSON text of each Conditional Access policy exactly as Microsoft Graph sent it, so a date such as
    "2026-01-01T00:00:00.1200000Z" keeps its trailing zeros.

    .LINK
    https://maester.dev/docs/commands/Invoke-MtGraphRequest
    #>
    [CmdletBinding()]
    param(
        # Graph endpoint such as "users".
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)]
        [string[]] $RelativeUri,
        # Specifies unique Id(s) for the URI endpoint. For example, users endpoint accepts Id or UPN.
        [Parameter(Mandatory = $false)]
        [string[]] $UniqueId,
        # Filters properties (columns).
        [Parameter(Mandatory = $false)]
        [string[]] $Select,
        # Filters results (rows). https://docs.microsoft.com/graph/query-parameters#filter-parameter
        [Parameter(Mandatory = $false)]
        [string] $Filter,
        # Parameters such as "$top".
        [Parameter(Mandatory = $false)]
        [hashtable] $QueryParameters,
        # API Version.
        [Parameter(Mandatory = $false)]
        [ValidateSet('v1.0', 'beta')]
        [string] $ApiVersion = 'v1.0',
        # HTTP Method to use for the request.
        [Parameter(Mandatory = $false)]
        [ValidateSet('GET', 'POST')]
        [string] $Method = 'GET',
        # Body for POST requests.
        [Parameter(Mandatory = $false)]
        [string] $Body,
        # Specifies consistency level.
        [Parameter(Mandatory = $false)]
        [string] $ConsistencyLevel = 'eventual',
        # Sends "Prefer: include-unknown-enum-members" so Graph returns enum members added after unknownFutureValue.
        [Parameter(Mandatory = $false)]
        [switch] $IncludeUnknownEnumMembers,
        # Only return first page of results.
        [Parameter(Mandatory = $false)]
        [switch] $DisablePaging,
        # Force individual requests to MS Graph.
        [Parameter(Mandatory = $false)]
        [switch] $DisableBatching,
        # Specify Batch size.
        [Parameter(Mandatory = $false)]
        [int] $BatchSize = 20,
        # Base URL for Microsoft Graph API.
        [Parameter(Mandatory = $false)]
        [uri] $GraphBaseUri,
        # Specify if this request should skip cache and go directly to Graph.
        [Parameter(Mandatory = $false)]
        [switch] $DisableCache,
        # The shape of the response. Keep the default (PSObject) unless your code cannot work without another type.
        # Responses are cached per output type, so a request for Hashtable, PSCustomObject or Json misses the
        # response that other checks already cached as PSObject and makes its own call to Microsoft Graph.
        # Json returns each object as the JSON text Graph sent, one string per item of a collection (after paging,
        # with -DisablePaging the items of the first page) or the whole object for a single object, even one with a
        # "value" property of its own. Nothing in it is parsed, so dates and text that looks like a date keep their
        # exact form. Items carry no @odata.context of their own.
        [Parameter(Mandatory = $false)]
        [ValidateSet('PSObject', 'PSCustomObject', 'Hashtable', 'Json')]
        [string] $OutputType = 'PSObject',
        # A reference to a variable that receives the @odata.deltaLink of the last page of a delta query (such as
        # groups/delta), or $null when the response has none. Pass it as -DeltaLink ([ref] $link). Paging is followed
        # as for any request, and the response is cached like any other: a delta link names its own state token, so
        # reading it again in the session is answered from the cache with the same changes and the same delta link.
        [Parameter(Mandatory = $false)]
        [ref] $DeltaLink
    )

    begin {
        # An explicit -GraphBaseUri is an intentional absolute endpoint override. Without one the
        # endpoint is read from the active Graph context on every invocation, so a context switch
        # inside a single session is picked up instead of reusing a stale session value.
        [bool] $IsEndpointOverride = -not [string]::IsNullOrEmpty($GraphBaseUri)
        # Read once, for the endpoint below and for the tenant in the cache key. An endpoint override
        # replaces the endpoint the context would give, not the tenant the connection is to, so the
        # tenant is read on that path as well.
        $MgContext = Get-MgContext
        if (!$IsEndpointOverride) {
            if (-not $MgContext -or [string]::IsNullOrEmpty($MgContext.Environment)) {
                throw "No active Microsoft Graph context. Ensure you are connected via 'Connect-Maester', or pass -GraphBaseUri to target an endpoint explicitly."
            }
            # Resolved on every invocation, not memoised. Memoising by environment name misses
            # an endpoint changed under that same name by Add-MgEnvironment or
            # Set-MgEnvironment, and the stale endpoint would then also produce the absolute
            # cache key, so a request could be answered from the previous endpoint's entry.
            # Measured cost of not caching it: Get-MgEnvironment is 0.031 ms per call against
            # a Graph round trip of tens of milliseconds.
            [string] $EnvironmentName = $MgContext.Environment
            Write-Verbose -Message ("Resolving the Graph endpoint for environment '{0}'." -f $EnvironmentName)
            # Get-MgEnvironment answers an unknown name with $null and writes no error
            # (measured against Microsoft.Graph.Authentication 2.41.2), so an environment the
            # SDK does not know leaves $GraphBaseUri null and surfaces four lines later as
            # "You cannot call a method on a null-valued expression" -- a message that names
            # neither the environment nor the cause. Refuse here, where the name is still in
            # hand. An environment registered with Add-MgEnvironment but given no
            # GraphEndpoint fails the same way and is caught by the same check.
            $ResolvedEndpoint = (Get-MgEnvironment -Name $EnvironmentName -ErrorAction SilentlyContinue).GraphEndpoint
            if ([string]::IsNullOrEmpty($ResolvedEndpoint)) {
                throw "The Microsoft Graph environment '$EnvironmentName' has no known Graph endpoint. Check the environment name with 'Get-MgEnvironment', or pass -GraphBaseUri to target an endpoint explicitly."
            }
            $GraphBaseUri = [uri] $ResolvedEndpoint
        }
        # Exposed for callers that read the session value; no longer used to route requests.
        $__MtSession.GraphBaseUri = $GraphBaseUri

        # No delta link until a response gives one, so a caller never reads one left from an earlier call.
        if ($DeltaLink) { $DeltaLink.Value = $null }

        # Responses are cached in the shape they were requested in, so a Hashtable response is never served to a
        # caller that asked for PSObject, or the other way round. The suffix starts with "_[" so the affected-object
        # inventory, which strips "_[" and "_{" suffixes from cache keys, still reads the request URL.
        $cacheKeySuffix = if ($OutputType -and $OutputType -ne 'PSObject') { "_[$OutputType]" } else { '' }

        $requestHeaders = @{ ConsistencyLevel = $ConsistencyLevel }
        if ($IncludeUnknownEnumMembers) {
            $requestHeaders['Prefer'] = 'include-unknown-enum-members'
            # A response read without the header carries unknownFutureValue, so it must not answer this request.
            $cacheKeySuffix += '_[IncludeUnknownEnumMembers]'
        }

        # The cache lives for the session, and a session can connect to a second tenant: the same request
        # against two tenants in one cloud produces the same uri, so without the tenant in the key the
        # second tenant is answered with the first tenant's data and nothing in the result says so. The
        # tenant goes in a "_{...}" suffix, not a prefix, because the affected-object inventory recovers
        # the request url by reading a cache key up to its first "_[" or "_{": a prefix would leave every
        # Graph entry unmatched and silently drop it from the report's affected objects.
        if ($MgContext.TenantId) { $cacheKeySuffix += "_{$($MgContext.TenantId)}" }

        # The endpoint itself can carry a path, for example a reverse proxy in front of Graph. A base
        # that does not end in a slash makes its last segment look like a document, which would put
        # that segment back into any uri made relative to it. Normalising the base once, here, is what
        # keeps the rest of this function from having to care whether the endpoint has a path.
        [uri] $TransportBaseUri = [uri] ($GraphBaseUri.AbsoluteUri.TrimEnd('/') + '/')

        # Whether a relative transport uri is safe for THIS endpoint. Measured against
        # Microsoft.Graph.Authentication 2.41.2 by calling InvokeMgGraphRequest.PrepareUri
        # directly: it builds a relative request from the base address's scheme and host only,
        # so both the endpoint's own path and an explicit port are dropped.
        #
        #   base https://graph.microsoft.com/          + v1.0/users -> https://graph.microsoft.com/v1.0/users
        #   base https://proxy.contoso.com/graph/      + v1.0/users -> https://proxy.contoso.com/v1.0/users
        #   base https://proxy.contoso.com:8443/graph/ + v1.0/users -> https://proxy.contoso.com/v1.0/users
        #
        # A relative uri is therefore only equivalent when the endpoint is a bare host on the
        # default port, which every published Microsoft cloud is. Anything else -- a reverse
        # proxy with a path, a non-default port -- goes out absolute, where nothing is dropped.
        [bool] $RelativeIsSafe = ($TransportBaseUri.AbsolutePath -eq '/') -and $TransportBaseUri.IsDefaultPort

        # Versioned root that every uri in this invocation is built from. Batch subrequest urls are
        # relative to it, so the base and the api version come off together and a base uri that
        # carries a path of its own does not leak into the subrequest. Built through UriBuilder so
        # it is normalised exactly like the request uris it is compared against.
        [string] $VersionedBaseUri = (New-Object System.UriBuilder -ArgumentList ($TransportBaseUri.AbsoluteUri + $ApiVersion)).Uri.AbsoluteUri.TrimEnd('/') + '/'

        # The requests that still have to be sent to Graph in a batch.
        $listRequests = New-Object 'System.Collections.Generic.List[psobject]'
        # Every request of a batched call, in the order it was asked for: answered from the cache, known to be
        # missing, or waiting for Graph. Results are written in this order, so a call that is partly answered
        # from the cache returns its objects in the same order as one that is not. Each slot carries the cache
        # key of its own request, so a paged response is cached under its own key once the request loop has ended.
        $batchSlots = New-Object 'System.Collections.Generic.List[psobject]'
        # Batch request id -> the slot of the request that id stands for.
        $batchSlotById = @{}
        # Only GET responses are cached, as for single requests.
        [bool] $UseBatchCache = !$DisableCache -and $Method -eq 'GET'

        # Batched requests that Graph throttled are retried up to this many attempts in all, waiting for the
        # Retry-After header, capped so one request cannot hold up the run for long.
        $BatchRetryStatusCodes = 429, 503, 504
        $BatchMaxAttempts = 4
        $BatchMaxRetryAfterSeconds = 60

        # The override-versus-relative decision lives here only, so the single-request path and the
        # batch path cannot drift apart. Relative by default is what lets Microsoft Graph PowerShell
        # route to the connected environment; absolute only when the caller overrode the endpoint.
        function Resolve-TransportUri ([uri] $RequestUri) {
            if ($IsEndpointOverride -or -not $RelativeIsSafe) { return $RequestUri.AbsoluteUri }
            return $TransportBaseUri.MakeRelativeUri($RequestUri).ToString()
        }

        function Format-Result ($results, $RawOutput) {
            if ($OutputType -eq 'Json') {
                # ConvertFrom-MtGraphJsonResponse gave a collection as an object whose value holds the text of each
                # item, and a single object as its text. The items are written as they are, with no @odata.context.
                if ($results -is [string]) { Write-Output $results }
                elseif ($null -ne $results) { foreach ($item in @($results.value)) { Write-Output $item } }
                return
            }
            # Check if 'value' property exists (not just truthy) to handle empty arrays
            $hasValueProperty = $null -ne $results -and $results.PSObject.Properties.Match('value').Count -gt 0
            if (!$RawOutput -and $hasValueProperty) {
                $dataContextName = '@odata.context'
                foreach ($result in $results.value) {
                    $outputResult = $result
                    if ($result -is [hashtable]) {
                        if (!$result.ContainsKey($dataContextName)) {
                            $outputResult = $result.Clone()
                            $outputResult.Add($dataContextName, ('{0}/$entity' -f $results.'@odata.context'))
                        }
                    } else {
                        if (!$result.PSObject.Properties[$dataContextName]) {
                            $outputResult = $result.PSObject.Copy()
                            $outputResult | Add-Member -MemberType NoteProperty -Name $dataContextName -Value ('{0}/$entity' -f $results.'@odata.context')
                        }
                    }
                    Write-Output $outputResult
                }
            } else { Write-Output $results }
        }

        # $CacheKey is the key of the request whose response this is. It is passed in rather than read
        # from the enclosing scope because the batch path completes its responses after the loop that
        # builds the requests has ended, so the last request's uri is the only one still in scope: every
        # paged response in a batch would otherwise be cached under the key of the last request.
        function Complete-Result ($Results, $DisablePaging, $CacheKey) {
            if (!$DisablePaging -and $results -and (Get-ObjectProperty $results '@odata.nextLink')) {
                # The "skipToken" are in rare cases not unique, so when it is processed, we can end up in a caching loop. By updating the cache with the original uri with the final result, we workaround this issue and have a faster cache.
                $resultList = New-Object -TypeName System.Collections.ArrayList
                $resultList.AddRange(@($results.value))
                # A Maester Backup run shows how far the read of a large list has got (Update-MtBackupView).
                $pageCount = if ($script:__MtBackupView) { Get-ObjectProperty $results '@odata.count' } else { $null }
                do {
                    if ($script:__MtBackupView -and -not ($__MtSession.RunEvents -and $__MtSession.RunEvents.Sending)) { Update-MtBackupView -Read $resultList.Count -ReadTotal $pageCount }
                    $results = Invoke-MtGraphRequestCache -Method $($Method) -Uri $results.'@odata.nextLink' -Headers $requestHeaders -OutputType $OutputType -DisableCache # Do not use cache as "skipTokens" is not always unique in large datasets and we may end with a loop
                    $resultList.AddRange(@($results.value))
                } while (Get-ObjectProperty $results '@odata.nextLink')
                $results.value = $resultList
                # Update the original request cache with the consolidated results
                if (!$DisableCache -and $CacheKey) {
                    $__MtSession.GraphCache[$CacheKey] = $results
                }
            }
            # The last page of a delta query carries the link to read the next changes from.
            if ($DeltaLink) {
                $link = if ($results -and $results -isnot [string]) { Get-ObjectProperty $results '@odata.deltaLink' }
                $DeltaLink.Value = if ($link) { [string]$link } else { $null }
            }
            Format-Result $results $DisablePaging
        }
    }

    process {
        ## Initialize
        $results = $null

        if (!$UniqueId) { [string[]] $UniqueId = '' }
        if ($DisableBatching -and ($RelativeUri.Count -gt 1 -or $UniqueId.Count -gt 1)) {
            Write-Warning ('This command is invoking {0} individual Graph requests. For better performance, remove the -DisableBatching parameter.' -f ($RelativeUri.Count * $UniqueId.Count))
        }

        ## Process Each RelativeUri
        foreach ($uri in $RelativeUri) {
            $uriQueryEndpoint = New-Object System.UriBuilder -ArgumentList ([IO.Path]::Combine($GraphBaseUri.AbsoluteUri, $ApiVersion, $uri))

            ## Combine query parameters from URI and cmdlet parameters
            if ($uriQueryEndpoint.Query) {
                [hashtable] $finalQueryParameters = ConvertFrom-QueryString $uriQueryEndpoint.Query -AsHashtable
                if ($QueryParameters) {
                    foreach ($ParameterName in $QueryParameters.Keys) {
                        $finalQueryParameters[$ParameterName] = $QueryParameters[$ParameterName]
                    }
                }
            } elseif ($QueryParameters) {
                [hashtable] $finalQueryParameters = @{}
                foreach ($ParameterName in $QueryParameters.Keys) {
                    $finalQueryParameters[$ParameterName] = $QueryParameters[$ParameterName]
                }
            }
            else { [hashtable] $finalQueryParameters = @{ } }
            if ($Select) { $finalQueryParameters['$select'] = $Select -join ',' }
            if ($Filter) { $finalQueryParameters['$filter'] = $Filter }
            $uriQueryEndpoint.Query = ConvertTo-QueryString $finalQueryParameters

            ## Invoke graph requests individually or save for single batch request
            foreach ($id in $UniqueId) {
                $uriQueryEndpointFinal = New-Object System.UriBuilder -ArgumentList $uriQueryEndpoint.Uri
                $uriQueryEndpointFinal.Path = ([IO.Path]::Combine($uriQueryEndpointFinal.Path, $id))

                # The cache key stays absolute, which is what keeps entries from one
                # environment from being served to another.
                $requestCacheKey = $uriQueryEndpointFinal.Uri.AbsoluteUri + $cacheKeySuffix

                if (!$DisableBatching -and ($RelativeUri.Count -gt 1 -or $UniqueId.Count -gt 1)) {
                    $batchUrl = $uriQueryEndpointFinal.Uri.AbsoluteUri -replace ('^{0}' -f [regex]::Escape($VersionedBaseUri)), ''
                    # Kept beside the request rather than on it, so the key never reaches the batch body.
                    $slot = [pscustomobject] @{ CacheKey = $requestCacheKey; Url = $batchUrl; Request = "$Method $(Resolve-TransportUri $uriQueryEndpointFinal.Uri)"; State = 'Pending'; Status = 0; Body = $null; Error = $null }
                    if ($UseBatchCache) {
                        if ((Get-MtGraphNotFoundCache).ContainsKey($requestCacheKey)) {
                            Write-Verbose ("Using graph cache (not found): $requestCacheKey")
                            $slot.State = 'NotFound'
                        } elseif ($__MtSession.GraphCache[$requestCacheKey]) {
                            Write-Verbose ("Using graph cache: $requestCacheKey")
                            $slot.Body = $__MtSession.GraphCache[$requestCacheKey]
                            $slot.State = 'Resolved'
                        }
                    }
                    if ($slot.State -eq 'Pending') {
                        ## Create batch request entry
                        $request = New-Object PSObject -Property @{
                            id      = $listRequests.Count #(New-Guid).ToString()
                            method  = $($Method)
                            url     = $batchUrl
                            headers = $requestHeaders
                        }
                        $listRequests.Add($request)
                        $batchSlotById[[string]$request.id] = $slot
                    }
                    $batchSlots.Add($slot)
                } else {
                    $results = Invoke-MtGraphRequestCache -Method $($Method) -Uri (Resolve-TransportUri $uriQueryEndpointFinal.Uri) -CacheKey $requestCacheKey -Headers $requestHeaders -OutputType $OutputType -DisableCache:$DisableCache -Body $Body
                    Complete-Result -Results $results -DisablePaging $DisablePaging -CacheKey $requestCacheKey
                }
            }
        }
    }

    end {
        if ($batchSlots.Count -gt 0) {
            # Writes the results of the requests that have an answer, in the order they were asked for, and stops
            # at the first one that is still waiting for Graph. Dot-sourced, so $nextSlot moves in this scope.
            $nextSlot = 0
            $writeResolvedSlots = {
                while ($nextSlot -lt $batchSlots.Count -and $batchSlots[$nextSlot].State -ne 'Pending') {
                    $slot = $batchSlots[$nextSlot]
                    $nextSlot++
                    if ($slot.State -eq 'Failed') {
                        # Any other failure stops the caller, so a check cannot report on the objects it did read
                        # as if they were all of them.
                        throw $slot.Error
                    }
                    if ($slot.State -eq 'Resolved') {
                        Complete-Result -Results $slot.Body -DisablePaging $DisablePaging -CacheKey $slot.CacheKey
                    }
                    # NotFound: an object that does not exist, such as a deleted user, returns nothing, as it would on its own.
                }
            }
            # The requests at the start that the cache answered need no call to Graph.
            . $writeResolvedSlots

            $uriQueryEndpoint = New-Object System.UriBuilder -ArgumentList ([IO.Path]::Combine($GraphBaseUri.AbsoluteUri, $ApiVersion, '$batch'))
            for ($iRequest = 0; $iRequest -lt $listRequests.Count; $iRequest += $BatchSize) {
                $indexEnd = [System.Math]::Min($iRequest + $BatchSize - 1, $listRequests.Count - 1)
                $sentRequests = @($listRequests[$iRequest..$indexEnd])
                $pendingRequests = $sentRequests
                $batchResponses = New-Object 'System.Collections.Generic.List[object]'

                # Each request in a batch succeeds or fails on its own. Graph throttles them one by one, so the
                # throttled ones (429, 503, 504) are sent again after the wait Graph asks for.
                for ($attempt = 1; $pendingRequests.Count -gt 0; $attempt++) {
                    $jsonRequests = New-Object psobject -Property @{ requests = $pendingRequests } | ConvertTo-Json -Depth 5
                    Write-Debug $jsonRequests

                    try {
                        $resultsBatch = Invoke-MtGraphRequestCache -Method POST -Uri (Resolve-TransportUri $uriQueryEndpoint.Uri) -CacheKey $uriQueryEndpoint.Uri.AbsoluteUri -Body $jsonRequests -OutputType $OutputType -DisableCache:$DisableCache
                    } catch {
                        # For the checkpoint of a run: none of these got an answer, and another batch that does must not hide that.
                        if ($__MtSession.RunEvents -and $null -ne $__MtSession.RunEvents.FailedRequests) {
                            foreach ($slot in $batchSlots) { if ($slot.State -eq 'Pending') { $null = $__MtSession.RunEvents.FailedRequests.Add($slot.Request) } }
                        }
                        throw
                    }

                    $retryIds = @()
                    $retryAfter = 0
                    $answeredIds = [System.Collections.Generic.HashSet[string]]::new()
                    foreach ($response in @($resultsBatch.responses)) {
                        $null = $answeredIds.Add([string]$response.id)
                        if ([int]$response.status -in $BatchRetryStatusCodes -and $attempt -lt $BatchMaxAttempts) {
                            $retryIds += [string]$response.id
                            $retryAfterHeader = 0
                            if ($response.headers -and [int]::TryParse([string]$response.headers.'Retry-After', [ref]$retryAfterHeader)) {
                                $retryAfter = [System.Math]::Max($retryAfter, $retryAfterHeader)
                            }
                        } else {
                            $batchResponses.Add($response)
                        }
                    }

                    # A request that Graph left out of its answer is sent again as well. Returning nothing for it
                    # would read as an object with no data, and a check would report on less than it asked for.
                    if ($attempt -lt $BatchMaxAttempts) {
                        $retryIds += @($pendingRequests | Where-Object { -not $answeredIds.Contains([string]$_.id) } | ForEach-Object { [string]$_.id })
                    }

                    $pendingRequests = @($pendingRequests | Where-Object { [string]$_.id -in $retryIds })
                    if ($pendingRequests.Count -gt 0) {
                        # Without a Retry-After header, back off 2, 4, 8 seconds.
                        $waitSeconds = if ($retryAfter -gt 0) { [System.Math]::Min($retryAfter, $BatchMaxRetryAfterSeconds) } else { [System.Math]::Pow(2, $attempt) }
                        Write-Verbose ("Graph throttled or did not answer {0} request(s) in a batch. Retrying in {1} second(s) (attempt {2} of {3})." -f $pendingRequests.Count, $waitSeconds, ($attempt + 1), $BatchMaxAttempts)
                        Start-Sleep -Seconds $waitSeconds
                    }
                }

                foreach ($response in $batchResponses) {
                    $slot = $batchSlotById[[string]$response.id]
                    if (-not $slot) { continue }
                    $status = [int]$response.status
                    $slot.Status = $status
                    $graphError = if ($response.body) { Get-ObjectProperty $response.body 'error' }
                    if ($status -eq 404) {
                        Write-Verbose "Graph returned 404 Not Found for '$($slot.Url)' in a batch. Skipping it."
                        $slot.State = 'NotFound'
                        if ($UseBatchCache) {
                            # Remembered as the error a single request for this object would throw.
                            (Get-MtGraphNotFoundCache)[$slot.CacheKey] = New-MtGraphNotFoundError -Uri $slot.Url -Body $response.body
                        }
                    } elseif ($status -ge 400) {
                        $message = "Graph batch request for '$($slot.Url)' failed with status $status"
                        if ($graphError) { $message += " ($($graphError.code)): $($graphError.message)" }
                        $category = switch ($status) {
                            401 { [System.Management.Automation.ErrorCategory]::AuthenticationError }
                            403 { [System.Management.Automation.ErrorCategory]::PermissionDenied }
                            429 { [System.Management.Automation.ErrorCategory]::LimitsExceeded }
                            default { [System.Management.Automation.ErrorCategory]::InvalidResult }
                        }
                        $slot.Error = [System.Management.Automation.ErrorRecord]::new([System.InvalidOperationException]::new($message), 'MtGraphBatchRequestFailed', $category, $slot.Url)
                        $slot.State = 'Failed'
                    } else {
                        $slot.Body = $response.body
                        $slot.State = 'Resolved'
                        # Cached like the response of a single request, so the next call for this object, alone
                        # or in a batch, does not go to Graph.
                        if ($UseBatchCache -and $response.body) { $__MtSession.GraphCache[$slot.CacheKey] = $response.body }
                    }
                }

                # A request Graph never answered fails like any other failed request, so a check cannot report on
                # the objects it did read as if they were all of them.
                foreach ($request in $sentRequests) {
                    $slot = $batchSlotById[[string]$request.id]
                    if ($slot.State -eq 'Pending') {
                        $message = "Graph sent no response for '$($slot.Url)' in a batch, after $BatchMaxAttempts attempts."
                        $slot.Error = [System.Management.Automation.ErrorRecord]::new([System.InvalidOperationException]::new($message), 'MtGraphBatchRequestNotAnswered', [System.Management.Automation.ErrorCategory]::InvalidResult, $slot.Url)
                        $slot.State = 'Failed'
                    }
                    # For the checkpoint of a run, as Send-MtRunRequestEvent does for a request of its own: the batch
                    # itself was answered. A 400 and a 404 are answers. Request reads as it does for a request of its own.
                    if ($__MtSession.RunEvents -and $null -ne $__MtSession.RunEvents.FailedRequests) {
                        if ($slot.State -eq 'Failed' -and $slot.Status -ne 400) { $null = $__MtSession.RunEvents.FailedRequests.Add($slot.Request) }
                        else { $null = $__MtSession.RunEvents.FailedRequests.Remove($slot.Request) }
                    }
                }
                . $writeResolvedSlots
            }
        }
    }
}
