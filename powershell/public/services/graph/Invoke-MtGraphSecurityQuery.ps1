function Invoke-MtGraphSecurityQuery {
    <#
    .SYNOPSIS
    Execute KQL query in Microsoft 365 Defender Advanced Hunting by using Graph API Security endpoint to get results programmatically.

    .DESCRIPTION
    This cmdlet allows you to execute KQL queries against the Microsoft 365 Defender Advanced Hunting API.
    It simplifies the process of querying and retrieving data from the Microsoft Defender XDR for integration of Maester checks.
    Throttled queries are attempted at most three times. If all attempts fail, the last Graph error is thrown
    instead of returning an empty result.

    .EXAMPLE
    Invoke-MtGraphSecurityQuery -Query "IdentityInfo | where isnotempty(PrivilegedEntraPimRoles)" -Timespan "P14D"

    # Get identities with eligible Entra roles of the last 14 days

    .EXAMPLE
    Invoke-MtGraphSecurityQuery -Query "DeviceInfo | take 10" -WorkspaceId "00000000-0000-0000-0000-000000000001"

    # Query a specific Log Analytics workspace when multiple Sentinel workspaces exist

    .LINK
    https://maester.dev/docs/commands/Invoke-MtGraphSecurityQuery
    #>
    [CmdletBinding()]
    param(
        # Valid KQL query
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)]
        [string] $Query,
        # Lookback/timespan for KQL query in ISO 8601 duration, e.g. P14D, PT6H, P2DT3H
        [Parameter(Mandatory = $false)]
        [ValidatePattern('^P(?=.+)(\d+Y)?(\d+M)?(\d+D)?(T(\d+H)?(\d+M)?(\d+S)?)?$')]
        [ValidateScript({
            try { [System.Xml.XmlConvert]::ToTimeSpan($_) | Out-Null; $true }
            catch { throw "Timespan must be ISO 8601 duration (e.g., P14D, PT6H, P2DT3H)." }
        })]
        [string] $Timespan = "P14D",
        # The Log Analytics workspace to query, by its workspace ID (a GUID), when you have several Microsoft Sentinel
        # workspaces. Defaults to GlobalSettings.SentinelWorkspaceId in maester-config.json. Microsoft Graph queries your
        # primary workspace when no ID is set, and also when it cannot find the workspace or you have no access to it.
        # Leave it out in national clouds, which do not support it.
        [Parameter(Mandatory = $false)]
        [guid] $WorkspaceId
    )

    process {
        # Each pipeline query has its own response, including when an attempt fails.
        $QueryResponse = $null
        $QueryResults = $null

        $EffectiveWorkspaceId = $null
        if ($PSBoundParameters.ContainsKey('WorkspaceId')) {
            if ($WorkspaceId -ne [guid]::Empty) {
                $EffectiveWorkspaceId = $WorkspaceId.ToString()
            }
        } else {
            $configuredWorkspaceId = Get-MtSetting -Name 'SentinelWorkspaceId'
            if (-not [string]::IsNullOrWhiteSpace([string]$configuredWorkspaceId)) {
                $parsedWorkspaceId = [guid]::Empty
                if (-not [guid]::TryParse([string]$configuredWorkspaceId, [ref]$parsedWorkspaceId) -or $parsedWorkspaceId -eq [guid]::Empty) {
                    throw "GlobalSettings.SentinelWorkspaceId ('$configuredWorkspaceId') is not a valid non-empty GUID."
                }
                $EffectiveWorkspaceId = $parsedWorkspaceId.ToString()
            }
        }

        $BodyHash = @{
            "Query" = $Query
            "Timespan" = $Timespan
        }
        if ($EffectiveWorkspaceId) {
            $BodyHash["workspaceId"] = $EffectiveWorkspaceId
        }
        $Body = $BodyHash | ConvertTo-Json

        $sleepDuration = 1
        $retry = $false
        $retryCount = 0
        $maxRetries = 3

        do {
            try {
                $retry = $false
                $QueryResponse = (Invoke-MtGraphRequest -ApiVersion "beta" -RelativeUri "security/runHuntingQuery" -Method POST -Body $Body -OutputType PSObject -ErrorVariable QueryError)
                $QueryResults = $QueryResponse.Results
            }
            catch {
                if ($_.Exception.Response.StatusCode.value__ -ne 429) {
                    $retry = $false
                    if ($QueryError[0].Message -match '{.*}$') {
                        $ErrorDetailsJson = ($QueryError[0].Message -split '\r?\n\r?\n', 2)[-1].Trim()   # grab content after the first empty line
                        $KqlQueryExecutionError = ($ErrorDetailsJson | ConvertFrom-Json).error.message
                        throw $KqlQueryExecutionError
                    }
                    throw $_
                    return
                } else {
                    $retry = $true
                    $retryCount++
                    if ($retryCount -ge $maxRetries) {
                        throw
                    }
                    Write-Verbose "API returned 429, retrying in $sleepDuration seconds (Attempt $retryCount of $maxRetries)"
                    Start-Sleep -Seconds $sleepDuration
                }
            }
        } until (-not $retry -or $retryCount -ge $maxRetries)

        if ( $QueryResults ) {
            # Convert JSON strings to objects
            $propertiesToConvert = ($QueryResponse.schema | Where-Object {$_.type -eq "Object"}).Name
            foreach ($item in $QueryResults) {
                foreach ($prop in $propertiesToConvert) {
                    if (![string]::IsNullOrWhiteSpace($item.$prop)) {
                        try {
                            $item.$prop = $item.$prop | ConvertFrom-Json -Depth 10
                        }
                        catch {
                            Write-Verbose "Failed to convert property $($item.$prop) on $($prop) for item with ID '$($item.Id)': $_"
                        }

                    }
                }
            }
        return $QueryResults
        }
    }
}
