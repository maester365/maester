function Invoke-MtSentinelRequest {
    <#
    .SYNOPSIS
    Issues a paginated read-only GET request to the Microsoft Sentinel (Microsoft.SecurityInsights) ARM API.

    .DESCRIPTION
    Follows ARM nextLink continuation URLs across all pages, distinguishes HTTP 401/403 authorization
    failures (Authorized = $false) from empty collections (Authorized = $true, Items = @()), and throws
    on non-401/403 ARM error responses.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Sentinel workspace object returned by Get-MtSentinelWorkspace.
        [Parameter(Mandatory)]
        [pscustomobject] $Workspace,

        # Relative path under Microsoft.SecurityInsights, such as alertRules or dataConnectors.
        [Parameter(Mandatory)]
        [string] $RelativePath,

        # Microsoft.SecurityInsights API version.
        [Parameter()]
        [string] $ApiVersion = '2024-03-01'
    )

    $trimmed = $RelativePath.TrimStart('/')
    $uri = "subscriptions/$($Workspace.SubscriptionId)/resourceGroups/$($Workspace.ResourceGroup)/providers/Microsoft.OperationalInsights/workspaces/$($Workspace.WorkspaceName)/providers/Microsoft.SecurityInsights/$trimmed"
    $response = Invoke-MtAzureRequest -RelativeUri $uri -ApiVersion $ApiVersion
    if ($null -eq $response) {
        return [pscustomobject]@{
            Authorized = $false
            Items      = @()
        }
    }

    if ($response.PSObject.Properties['error'] -and $response.error) {
        $code = if ($response.error.PSObject.Properties['code']) { [string]$response.error.code } else { 'ArmError' }
        $msg = if ($response.error.PSObject.Properties['message']) { [string]$response.error.message } else { 'Unknown Azure Resource Manager error.' }
        throw "Sentinel ARM request '$trimmed' failed ($code): $msg"
    }

    $items = [System.Collections.Generic.List[object]]::new()
    if ($response.PSObject.Properties['value']) {
        foreach ($entry in @($response.value)) {
            if ($null -ne $entry) { $items.Add($entry) }
        }
    } else {
        $items.Add($response)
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
                Items      = @()
            }
        }
        $pageBody = if ($rawPage.Content) { $rawPage.Content | ConvertFrom-Json } else { $null }
        if ($rawPage.StatusCode -lt 200 -or $rawPage.StatusCode -ge 300 -or ($pageBody -and $pageBody.PSObject.Properties['error'] -and $pageBody.error)) {
            $errMsg = if ($pageBody -and $pageBody.error) { "$($pageBody.error.code): $($pageBody.error.message)" } else { "HTTP $($rawPage.StatusCode)" }
            throw "Sentinel ARM pagination request '$trimmed' failed: $errMsg"
        }
        if ($pageBody -and $pageBody.PSObject.Properties['value']) {
            foreach ($entry in @($pageBody.value)) {
                if ($null -ne $entry) { $items.Add($entry) }
            }
        }
        $nextLink = if ($pageBody -and $pageBody.PSObject.Properties['nextLink']) { [string]$pageBody.nextLink } else { '' }
    }

    return [pscustomobject]@{
        Authorized = $true
        Items      = $items.ToArray()
    }
}
