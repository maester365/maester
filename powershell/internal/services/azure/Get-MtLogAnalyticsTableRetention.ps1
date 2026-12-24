function Get-MtLogAnalyticsTableRetention {
    <#
    .SYNOPSIS
    Retrieves Log Analytics table retention settings for a Microsoft Sentinel workspace.

    .DESCRIPTION
    Queries Microsoft.OperationalInsights/workspaces/{workspace}/tables (following nextLink pagination)
    and resolves each table's effective interactive retention period, distinguishing explicit overrides
    from tables inheriting the workspace default.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Sentinel workspace object returned by Get-MtSentinelWorkspace.
        [Parameter(Mandatory)]
        [pscustomobject] $Workspace
    )

    $uri = "subscriptions/$($Workspace.SubscriptionId)/resourceGroups/$($Workspace.ResourceGroup)/providers/Microsoft.OperationalInsights/workspaces/$($Workspace.WorkspaceName)/tables"
    $response = Invoke-MtAzureRequest -RelativeUri $uri -ApiVersion '2023-09-01'
    if ($null -eq $response) {
        return [pscustomobject]@{
            Authorized = $false
            Tables     = @{}
        }
    }

    if ($response.PSObject.Properties['error'] -and $response.error) {
        $code = if ($response.error.PSObject.Properties['code']) { [string]$response.error.code } else { 'ArmError' }
        $msg = if ($response.error.PSObject.Properties['message']) { [string]$response.error.message } else { 'Unknown error.' }
        throw "Failed to read Log Analytics table retention ($code): $msg"
    }

    $allRows = [System.Collections.Generic.List[object]]::new()
    if ($response.PSObject.Properties['value']) {
        foreach ($row in @($response.value)) {
            if ($null -ne $row) { $allRows.Add($row) }
        }
    }

    $nextLink = if ($response.PSObject.Properties['nextLink']) { [string]$response.nextLink } else { '' }
    $pageCount = 1
    while (-not [string]::IsNullOrWhiteSpace($nextLink) -and $pageCount -lt 100) {
        $pageCount++
        $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
        $answered = $false
        try {
            $rawPage = Invoke-AzRestMethod -Method GET -Uri $nextLink
            $answered = $true
        } finally {
            if ($requestClock) { Send-MtRunRequestEvent -Service Azure -Path $nextLink -Status $(if ($answered) { $rawPage.StatusCode }) -Failed:(-not $answered -or $rawPage.StatusCode -ge 400) -Clock $requestClock }
        }
        if ($rawPage.StatusCode -in 401, 403) {
            return [pscustomobject]@{
                Authorized = $false
                Tables     = @{}
            }
        }
        $pageBody = if ($rawPage.Content) { $rawPage.Content | ConvertFrom-Json } else { $null }
        if ($rawPage.StatusCode -lt 200 -or $rawPage.StatusCode -ge 300 -or ($pageBody -and $pageBody.PSObject.Properties['error'] -and $pageBody.error)) {
            $errMsg = if ($pageBody -and $pageBody.error) { "$($pageBody.error.code): $($pageBody.error.message)" } else { "HTTP $($rawPage.StatusCode)" }
            throw "Failed to paginate Log Analytics tables: $errMsg"
        }
        if ($pageBody -and $pageBody.PSObject.Properties['value']) {
            foreach ($row in @($pageBody.value)) {
                if ($null -ne $row) { $allRows.Add($row) }
            }
        }
        $nextLink = if ($pageBody -and $pageBody.PSObject.Properties['nextLink']) { [string]$pageBody.nextLink } else { '' }
    }

    $tableMap = @{}
    foreach ($t in $allRows) {
        if (-not $t.name -or -not $t.properties) { continue }
        $isDefault = $t.properties.PSObject.Properties['retentionInDaysAsDefault'] -and $t.properties.retentionInDaysAsDefault -eq $true
        $rawRetention = if ($t.properties.PSObject.Properties['retentionInDays'] -and $null -ne $t.properties.retentionInDays) {
            [int]$t.properties.retentionInDays
        } else {
            -1
        }
        $effective = if ($isDefault -or $rawRetention -lt 0) {
            $Workspace.RetentionInDays
        } else {
            $rawRetention
        }
        $tableMap[[string]$t.name] = [pscustomobject]@{
            Name          = [string]$t.name
            EffectiveDays = $effective
            IsInherited   = ($isDefault -or $rawRetention -lt 0)
        }
    }

    return [pscustomobject]@{
        Authorized = $true
        Tables     = $tableMap
    }
}
