function Invoke-MtAzureRequest {
    <#
    .SYNOPSIS
    Invoke a REST API request to the Azure Management API.

    .DESCRIPTION
    This function allows you to make REST API requests to the Azure Management API.
    It is a wrapper around the Invoke-AzRest function, providing a simplified interface.

    GET responses are cached in the Maester session so checks read from one consistent snapshot of the tenant.
    ARM GET list responses that return a nextLink are followed automatically across pages.
    Use Clear-MtGraphCache or -DisableCache to bypass the session cache.

    .EXAMPLE
    Invoke-MtAzureRequest -RelativeUri 'subscriptions'


    .LINK
    https://maester.dev/docs/commands/Invoke-MtAzureRequest
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingCmdletAliases', '', Justification = 'Invoke-MtAzureRequest is required')]
    [CmdletBinding()]
    param(
        # Graph endpoint such as "users".
        [Parameter(Mandatory = $true)]
        [Alias('Path')]
        [string] $RelativeUri,

        # The HTTP method to use. Default is GET.
        [Parameter(Mandatory = $false)]
        [ValidateSet('GET', 'POST', 'PATCH', 'DELETE', 'PUT')]
        [string] $Method = 'GET',

        # The API version to use. Default is 2024-11-01
        [Parameter(Mandatory = $false)]
        $ApiVersion = '2024-11-01',

        # Filter parameters to include in the request. E.g. "displayName eq 'John'"
        [Parameter(Mandatory = $false)]
        [string] $Filter,

        # Select parameters to include in the request. E.g. "id,displayName"
        [Parameter(Mandatory = $false)]
        [string] $Select,

        # The body payload for POST/PATCH/PUT requests
        [Parameter(Mandatory = $false)]
        [Alias('Body')]
        [string] $Payload = $null,

        # Use Microsoft Graph endpoint. Defaults to Azure Resource Manager, if enabled requests will go to Microsoft Graph
        [Parameter(Mandatory = $false)]
        [switch] $Graph,

        # Bypass the session cache for GET requests and query Azure directly.
        [Parameter(Mandatory = $false)]
        [switch] $DisableCache
    )

    # Build params to be sent to Invoke-AzRest
    $params = @{
        Method = $Method
    }

    if ($Payload) {
        $params['Payload'] = $Payload
    }

    $azContext = $null
    try {
        $azContext = Get-AzContext -ErrorAction SilentlyContinue
    } catch {
        Write-Debug "Could not resolve AzContext: $_"
    }
    $contextTenant = if ($azContext -and $azContext.Tenant -and $azContext.Tenant.Id) { [string]$azContext.Tenant.Id } else { '' }
    $contextAccount = if ($azContext -and $azContext.Account -and $azContext.Account.Id) { [string]$azContext.Account.Id } else { '' }
    $contextArmEndpoint = if ($azContext -and $azContext.Environment -and $azContext.Environment.ResourceManagerUrl) { ([string]$azContext.Environment.ResourceManagerUrl).TrimEnd('/') } else { '' }

    if ($Graph) {
        $baseUri = if ($azContext -and $azContext.Environment -and $azContext.Environment.ExtendedProperties) {
            $azContext.Environment.ExtendedProperties.MicrosoftGraphUrl
        } else {
            $null
        }
        if ( -not $baseUri) { $baseUri = 'https://graph.microsoft.com' }
        if ($ApiVersion -ne 'v1.0' -and $ApiVersion -ne 'beta') { $ApiVersion = 'v1.0' }

        # Joined with '/', not Path.Combine: that uses a backslash on Windows, and Azure reports the Graph address without a trailing slash.
        $uriQueryEndpoint = New-Object System.UriBuilder -ArgumentList ('{0}/{1}/{2}' -f $baseUri.TrimEnd('/'), $ApiVersion, $RelativeUri.TrimStart('/'))

        ## Combine query parameters from URI and cmdlet parameters
        if ($uriQueryEndpoint.Query) {
            [hashtable] $finalQueryParameters = ConvertFrom-QueryString $uriQueryEndpoint.Query -AsHashtable
            if ($QueryParameters) {
                foreach ($ParameterName in $QueryParameters.Keys) {
                    $finalQueryParameters[$ParameterName] = $QueryParameters[$ParameterName]
                }
            }
        } elseif ($QueryParameters) { [hashtable] $finalQueryParameters = $QueryParameters }
        else { [hashtable] $finalQueryParameters = @{ } }
        if ($Select) { $finalQueryParameters['$select'] = $Select -join ',' }
        if ($Filter) { $finalQueryParameters['$filter'] = $Filter }
        $uriQueryEndpoint.Query = ConvertTo-QueryString $finalQueryParameters

        $params['Uri'] = $uriQueryEndpoint.Uri
    } else {
        $path = $RelativeUri + "?api-version=$ApiVersion"
        if ($Filter) {
            $path += '&$Filter=' + $Filter
        }

        $params['Path'] = $path
    }

    $normalizedMethod = $Method.ToUpperInvariant()
    $eventService = if ($Graph) { 'Graph' } else { 'Azure' }
    $eventPath = if ($Graph) { [string]$params['Uri'] } else { $params['Path'] }
    $cacheNamespace = if ($Graph) {
        "GRAPH|$contextTenant|$contextAccount|"
    } else {
        "ARM|$contextTenant|$contextAccount|$contextArmEndpoint|"
    }
    $cacheKey = if ($Graph) {
        "${cacheNamespace}$normalizedMethod|$($params['Uri'].AbsoluteUri)"
    } else {
        "${cacheNamespace}$normalizedMethod|$($params['Path'].TrimStart('/'))"
    }

    if ($normalizedMethod -eq 'GET' -and -not $DisableCache -and $__MtSession -and $__MtSession.AzureCache -and $__MtSession.AzureCache.ContainsKey($cacheKey)) {
        Write-Verbose "Returning cached Azure response for $cacheKey"
        if ($__MtSession.RunEvents) {
            Send-MtRunRequestEvent -Service $eventService -Method $normalizedMethod -Path $eventPath -Status 200 -FromCache
        }
        $cachedEntry = $__MtSession.AzureCache[$cacheKey]
        if ($null -eq $cachedEntry) { return $null }
        if ($cachedEntry -is [string]) {
            if ([string]::IsNullOrWhiteSpace($cachedEntry)) { return $null }
            return ConvertFrom-Json -InputObject $cachedEntry -NoEnumerate -ErrorAction Stop
        }
        return $cachedEntry
    }

    Write-Verbose "Invoking REST method: $Method $eventPath"
    Write-Verbose ($params | ConvertTo-Json -Depth 3)
    $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
    $answered = $false
    try {
        $result = Invoke-AzRest @params
        $answered = $true
    } finally {
        if ($requestClock) { Send-MtRunRequestEvent -Service $eventService -Method $Method -Path $eventPath -Status $(if ($answered) { $result.StatusCode }) -Failed:(-not $answered -or $result.StatusCode -ge 400) -Clock $requestClock }
    }

    if (-not $Graph -and $Method -eq 'GET') {
        if ($result.StatusCode -in 401, 403) {
            Write-Verbose "Azure Resource Manager answered $($result.StatusCode) for $Method $RelativeUri; returning `$null."
            return $null
        }
        if ($result.StatusCode -lt 200 -or $result.StatusCode -ge 300) {
            $errDetail = ''
            if ($result.Content) {
                try {
                    $errBody = ConvertFrom-Json -InputObject $result.Content -ErrorAction Stop
                    if ($errBody -and $errBody.PSObject.Properties['error'] -and $errBody.error) {
                        $errDetail = " ($($errBody.error.code): $($errBody.error.message))"
                    }
                } catch {
                    Write-Debug "Could not parse ARM error body: $_"
                }
            }
            throw "Azure Resource Manager request '$RelativeUri' failed with HTTP $($result.StatusCode)$errDetail."
        }
    }

    $parsed = if ([string]::IsNullOrWhiteSpace($result.Content)) {
        $null
    } else {
        ConvertFrom-Json -InputObject $result.Content -NoEnumerate -ErrorAction Stop
    }

    # Follow ARM nextLink pagination for GET list responses so callers receive all pages from one cached snapshot.
    $paginationComplete = $true
    $wasPaginated = $false
    if (-not $Graph -and $normalizedMethod -eq 'GET' -and $parsed -is [pscustomobject] -and $parsed.PSObject.Properties['nextLink'] -and -not [string]::IsNullOrWhiteSpace([string]$parsed.nextLink)) {
        $wasPaginated = $true
        $allValues = [System.Collections.Generic.List[object]]::new()
        if ($parsed.PSObject.Properties['value'] -and $null -ne $parsed.value) {
            foreach ($item in @($parsed.value)) {
                if ($null -ne $item) { $allValues.Add($item) }
            }
        }

        $expectedArmHost = $null
        $armUri = $null
        if ($contextArmEndpoint -and [System.Uri]::TryCreate($contextArmEndpoint, [System.UriKind]::Absolute, [ref]$armUri)) {
            $expectedArmHost = $armUri.Host
        }

        $seenLinks = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $nextLink = [string]$parsed.nextLink
        $pageCount = 1
        $maxPages = 100

        while (-not [string]::IsNullOrWhiteSpace($nextLink) -and $pageCount -lt $maxPages) {
            $nextUri = $null
            if (-not [System.Uri]::TryCreate($nextLink, [System.UriKind]::Absolute, [ref]$nextUri) -or $nextUri.Scheme -ne 'https') {
                throw "Invalid Azure Resource Manager nextLink for '$RelativeUri': '$nextLink'."
            }
            if ($expectedArmHost -and $nextUri.Host -ne $expectedArmHost) {
                throw "Refusing to follow Azure Resource Manager nextLink for '$RelativeUri' pointing to unexpected host '$($nextUri.Host)'."
            }
            if (-not $seenLinks.Add($nextLink)) {
                throw "Azure Resource Manager pagination for '$RelativeUri' encountered a repeated nextLink: '$nextLink'."
            }

            $pageCount++
            $pageClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
            $pageAnswered = $false
            try {
                $rawPage = Invoke-AzRest -Method GET -Uri $nextLink
                $pageAnswered = $true
            } finally {
                if ($pageClock) { Send-MtRunRequestEvent -Service Azure -Method GET -Path $nextLink -Status $(if ($pageAnswered) { $rawPage.StatusCode }) -Failed:(-not $pageAnswered -or $rawPage.StatusCode -ge 400) -Clock $pageClock }
            }

            if ($rawPage.StatusCode -in 401, 403) {
                Write-Verbose "Azure Resource Manager answered $($rawPage.StatusCode) while paginating $RelativeUri; returning partial page results with nextLink preserved and skipping cache."
                $paginationComplete = $false
                break
            }
            if ($rawPage.StatusCode -lt 200 -or $rawPage.StatusCode -ge 300) {
                $pageErrDetail = ''
                if ($rawPage.Content) {
                    try {
                        $pageErrBody = ConvertFrom-Json -InputObject $rawPage.Content -ErrorAction Stop
                        if ($pageErrBody -and $pageErrBody.PSObject.Properties['error'] -and $pageErrBody.error) {
                            $pageErrDetail = " ($($pageErrBody.error.code): $($pageErrBody.error.message))"
                        }
                    } catch {
                        Write-Debug "Could not parse ARM pagination error body: $_"
                    }
                }
                throw "Azure Resource Manager pagination request for '$RelativeUri' failed with HTTP $($rawPage.StatusCode)$pageErrDetail."
            }

            $pageBody = if ([string]::IsNullOrWhiteSpace($rawPage.Content)) {
                $null
            } else {
                ConvertFrom-Json -InputObject $rawPage.Content -NoEnumerate -ErrorAction Stop
            }

            if ($pageBody -and $pageBody.PSObject.Properties['error'] -and $pageBody.error) {
                throw "Azure Resource Manager pagination request for '$RelativeUri' failed ($($pageBody.error.code): $($pageBody.error.message))."
            }
            # A page with no list is not the end of the list: without this, a partial list would be cached as complete.
            if (-not $pageBody -or -not $pageBody.PSObject.Properties['value'] -or $pageBody.value -isnot [System.Collections.IList]) {
                throw "Azure Resource Manager pagination request for '$RelativeUri' returned a page without a value list."
            }
            if ($null -ne $pageBody.value) {
                foreach ($item in @($pageBody.value)) {
                    if ($null -ne $item) { $allValues.Add($item) }
                }
            }

            $nextLink = if ($pageBody -and $pageBody.PSObject.Properties['nextLink']) { [string]$pageBody.nextLink } else { '' }
        }

        if (-not [string]::IsNullOrWhiteSpace($nextLink)) {
            $paginationComplete = $false
            $parsed.nextLink = $nextLink
        } else {
            $parsed.PSObject.Properties.Remove('nextLink')
        }
        $parsed | Add-Member -NotePropertyName value -NotePropertyValue $allValues.ToArray() -Force
    }

    $isSuccessBody = $result.StatusCode -ge 200 -and $result.StatusCode -lt 300 -and
        -not ($parsed -is [pscustomobject] -and $parsed.PSObject.Properties['error'] -and $parsed.error)
    if ($normalizedMethod -eq 'GET') {
        if (-not $DisableCache -and $paginationComplete -and $isSuccessBody -and $__MtSession) {
            if ($null -eq $__MtSession.AzureCache) { $__MtSession.AzureCache = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal) }
            # Store an immutable JSON snapshot so caller mutations cannot corrupt subsequent cache hits.
            $__MtSession.AzureCache[$cacheKey] = if ($null -eq $parsed) {
                $null
            } elseif ($wasPaginated) {
                ConvertTo-Json -InputObject $parsed -Depth 100 -Compress
            } else {
                [string]$result.Content
            }
        }
    } elseif ($isSuccessBody -and $__MtSession -and $__MtSession.AzureCache) {
        # Keep read-after-write behavior consistent for app/management commands (e.g. Add-MtMaesterAppFederatedCredential).
        $getPrefix = "${cacheNamespace}GET|"
        foreach ($existingKey in @($__MtSession.AzureCache.Keys)) {
            if ($existingKey.StartsWith($getPrefix, [System.StringComparison]::Ordinal)) {
                $null = $__MtSession.AzureCache.Remove($existingKey)
            }
        }
    }

    return $parsed
}
