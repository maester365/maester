function Invoke-MtSocLogAnalyticsQuery {
    <#
    .SYNOPSIS
    Runs a read-only KQL query against a Microsoft Sentinel Log Analytics workspace via the Log Analytics REST API.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string] $WorkspaceId,

        [Parameter(Mandatory)]
        [string] $Query,

        [Parameter()]
        [string] $Timespan = 'P14D'
    )

    $tokenResult = Get-AzAccessToken -ResourceUrl 'https://api.loganalytics.io' -ErrorAction Stop
    $rawToken = $tokenResult.Token
    $bearerToken = if ($rawToken -is [System.Security.SecureString]) {
        [System.Net.NetworkCredential]::new('', $rawToken).Password
    } else {
        [string]$rawToken
    }

    $headers = @{
        Authorization = "Bearer $bearerToken"
    }
    $body = @{
        query    = $Query
        timespan = $Timespan
    } | ConvertTo-Json -Depth 4

    $response = Invoke-RestMethod -Method Post -Uri "https://api.loganalytics.io/v1/workspaces/$WorkspaceId/query" -Headers $headers -Body $body -ContentType 'application/json' -ErrorAction Stop

    if (-not $response -or -not $response.tables -or $response.tables.Count -eq 0) {
        return @()
    }

    $table = $response.tables[0]
    $columns = @($table.columns | ForEach-Object { [string]$_.name })
    $rows = [System.Collections.Generic.List[pscustomobject]]::new()

    foreach ($row in @($table.rows)) {
        $obj = [ordered]@{}
        for ($i = 0; $i -lt $columns.Count; $i++) {
            $obj[$columns[$i]] = if ($i -lt $row.Count) { $row[$i] } else { $null }
        }
        $rows.Add([pscustomobject]$obj)
    }

    return $rows.ToArray()
}
