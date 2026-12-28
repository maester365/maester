function Invoke-MtAzureResourceGraphRequest {
    <#
    .SYNOPSIS
    Invoke a query request to the Azure Resource Graph.

    .DESCRIPTION
    This function allows you to query resources across Azure subscriptions using Azure Resource Graph.
    It provides a simplified interface for resource discovery and exploration.

    Successful query results are cached in the Maester session by query text and API version so checks read
    from one consistent snapshot of the tenant. Use Clear-MtGraphCache or -DisableCache to query again.

    .EXAMPLE
    Invoke-MtAzureResourceGraphRequest -Query "Resources | where type =~ 'Microsoft.Compute/virtualMachines'"

    Lists all Azure virtual machines

    .EXAMPLE
    Invoke-MtAzureResourceGraphRequest -Query "ResourceContainers | where type=='microsoft.resources/subscriptions'"

    Lists all Azure subscriptions

    .LINK
    https://maester.dev/docs/commands/Invoke-MtAzureResourceGraphRequest
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        # The Resource Graph query to execute using KQL (Kusto Query Language)
        [Parameter(Mandatory = $true)]
        [string] $Query,

        # The API version to use for the Azure Resource Graph REST API
        [Parameter(Mandatory = $false)]
        [string] $ApiVersion = '2021-03-01',

        # Bypass the session cache and query Azure Resource Graph directly.
        [Parameter(Mandatory = $false)]
        [switch] $DisableCache
    )

    # Get the Azure Resource Manager URL and identity from the current Azure context so cache entries are isolated per tenant/account/cloud
    $azContext = Get-AzContext
    $resourceUrl = $azContext.Environment.ResourceManagerUrl
    $contextTenant = if ($azContext -and $azContext.Tenant -and $azContext.Tenant.Id) { [string]$azContext.Tenant.Id } else { '' }
    $contextAccount = if ($azContext -and $azContext.Account -and $azContext.Account.Id) { [string]$azContext.Account.Id } else { '' }

    # Build the complete URL for the Azure Resource Graph API endpoint
    $resourceGraphUrl = "$($resourceUrl)providers/Microsoft.ResourceGraph/resources?api-version=$($ApiVersion)"
    $cacheKey = "ARG|$contextTenant|$contextAccount|$resourceGraphUrl|$Query"

    if (-not $DisableCache -and $__MtSession -and $__MtSession.AzureCache -and $__MtSession.AzureCache.ContainsKey($cacheKey)) {
        Write-Verbose "Returning cached Azure Resource Graph response for query."
        if ($__MtSession.RunEvents) {
            Send-MtRunRequestEvent -Service Azure -Method POST -Path $resourceGraphUrl -Status 200 -FromCache
        }
        $cachedEntry = $__MtSession.AzureCache[$cacheKey]
        if ($cachedEntry -is [string]) {
            if ([string]::IsNullOrWhiteSpace($cachedEntry) -or $cachedEntry -eq '[]') { return @() }
            return @(ConvertFrom-Json -InputObject $cachedEntry -ErrorAction Stop)
        }
        return $cachedEntry
    }

    Write-Verbose "Resource Graph URL: $resourceGraphUrl"
    Write-Verbose "Retrieving all results with pagination"

    $allResults = New-Object 'System.Collections.Generic.List[psobject]'

    # Initialize pagination variables
    $currentSkip = 0                    # How many records to skip (for pagination)
    $pageSize = 1000                    # Maximum page size for Azure Resource Graph
    $skipToken = $null                  # Token for proper pagination (Azure-specific)

    # Start pagination loop - continues until all data is retrieved
    do {
        $requestOptions = @{
            '$skip' = $currentSkip          # Skip this many records (for subsequent pages)
            '$top' = $pageSize              # Return this many records per page
        }

        # Add skipToken if available (Azure's preferred pagination method)
        if ($skipToken) {
            $requestOptions['$skipToken'] = $skipToken
        }

        $body = @{
            query = $Query
            options = $requestOptions
        } | ConvertTo-Json -Depth 5

        Write-Verbose "Querying Azure Resource Graph (skip: $currentSkip, top: $pageSize)"

        $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
        $answered = $false
        try {
            $result = Invoke-AzRestMethod -Method POST -Uri $resourceGraphUrl -Payload $body
            $answered = $true
        } finally {
            if ($requestClock) { Send-MtRunRequestEvent -Service Azure -Method POST -Path $resourceGraphUrl -Status $(if ($answered) { $result.StatusCode }) -Failed:(-not $answered -or $result.StatusCode -ge 400) -Clock $requestClock }
        }

        # Check if the request was successful (HTTP status codes 200-299)
        if ($result.StatusCode -ge 200 -and $result.StatusCode -lt 300) {
            $response = ConvertFrom-Json -InputObject $result.Content -ErrorAction Stop

            # Check if the response contains data and handle different response formats from Azure Resource Graph
            if ($response.data) {
                if ($response.data -is [array]) {
                    # Multiple results: cast to PSObject array and add all items efficiently
                    $allResults.AddRange([PSObject[]]$response.data)
                } else {
                    # Single result: add the single object to our list
                    $allResults.Add($response.data)
                }
            } else {
                Write-Verbose "No data found in response"
            }

            # Prepare for next iteration of pagination
            $currentSkip += $pageSize

            # Check if there are more results to fetch
            $skipToken = $response.'$skipToken'
            $hasMoreResults = $null -ne $skipToken
        } else {
            throw "Error querying Azure Resource Graph. Status code: $($result.StatusCode). Content: $($result.Content)"
        }
    } while ($hasMoreResults)  # Continue looping while there are more results to fetch

    Write-Verbose "Total results retrieved: $($allResults.Count)"

    # Convert the Generic List to a PowerShell array and cache an immutable JSON snapshot unless bypassed
    $output = $allResults.ToArray()
    if (-not $DisableCache -and $__MtSession) {
        if ($null -eq $__MtSession.AzureCache) { $__MtSession.AzureCache = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal) }
        $__MtSession.AzureCache[$cacheKey] = if ($output.Count -eq 0) {
            '[]'
        } else {
            ConvertTo-Json -InputObject $output -Depth 100 -Compress
        }
    }
    return $output
}
