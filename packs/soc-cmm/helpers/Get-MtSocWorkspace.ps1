function Get-MtSocWorkspace {
    <#
    .SYNOPSIS
    Resolves the Microsoft Sentinel Log Analytics workspace from pack settings or Azure Resource Graph.

    .DESCRIPTION
    Reads SocCmm.SubscriptionId, SocCmm.ResourceGroup, SocCmm.WorkspaceName, and SocCmm.WorkspaceId when configured.
    When any value is omitted, queries Azure Resource Graph to discover the Sentinel-onboarded Log Analytics workspace.
    Returns $null when no Sentinel workspace is found.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $subscriptionId = [string](Get-MtSetting -Name 'SocCmm.SubscriptionId' -Default '')
    $resourceGroup = [string](Get-MtSetting -Name 'SocCmm.ResourceGroup' -Default '')
    $workspaceName = [string](Get-MtSetting -Name 'SocCmm.WorkspaceName' -Default '')
    $workspaceId = [string](Get-MtSetting -Name 'SocCmm.WorkspaceId' -Default '')

    if (-not [string]::IsNullOrWhiteSpace($subscriptionId) -and
        -not [string]::IsNullOrWhiteSpace($resourceGroup) -and
        -not [string]::IsNullOrWhiteSpace($workspaceName) -and
        -not [string]::IsNullOrWhiteSpace($workspaceId)) {
        $armPath = "subscriptions/$subscriptionId/resourceGroups/$resourceGroup/providers/Microsoft.OperationalInsights/workspaces/$workspaceName"
        $wsDetails = Invoke-MtAzureRequest -RelativeUri $armPath -ApiVersion '2023-09-01'
        $retention = if ($wsDetails -and $wsDetails.properties -and $null -ne $wsDetails.properties.retentionInDays) {
            [int]$wsDetails.properties.retentionInDays
        } else {
            $null
        }
        return [pscustomobject]@{
            SubscriptionId  = $subscriptionId
            ResourceGroup   = $resourceGroup
            WorkspaceName   = $workspaceName
            WorkspaceId     = $workspaceId
            RetentionInDays = $retention
            ResourceId      = "/$armPath"
            Location        = if ($wsDetails) { [string]$wsDetails.location } else { '' }
            AutoDiscovered  = $false
        }
    }

    $argQuery = @"
Resources
| where type =~ 'microsoft.operationsmanagement/solutions'
| where name startswith 'SecurityInsights('
| extend workspaceResourceId = tolower(tostring(properties.workspaceResourceId))
| project workspaceResourceId
| join kind=inner (
    Resources
    | where type =~ 'microsoft.operationalinsights/workspaces'
    | extend workspaceResourceId = tolower(id)
    | project workspaceResourceId, id, subscriptionId, resourceGroup, name, location, customerId = tostring(properties.customerId), retentionInDays = toint(properties.retentionInDays)
) on workspaceResourceId
| project id, subscriptionId, resourceGroup, name, location, customerId, retentionInDays
"@

    $discovered = @(Invoke-MtAzureResourceGraphRequest -Query $argQuery)
    if ($discovered.Count -eq 0) {
        return $null
    }

    # Filter if the user supplied partial hints such as WorkspaceName or SubscriptionId.
    $match = $discovered | Where-Object {
        ([string]::IsNullOrWhiteSpace($subscriptionId) -or $_.subscriptionId -eq $subscriptionId) -and
        ([string]::IsNullOrWhiteSpace($resourceGroup) -or $_.resourceGroup -eq $resourceGroup) -and
        ([string]::IsNullOrWhiteSpace($workspaceName) -or $_.name -eq $workspaceName) -and
        ([string]::IsNullOrWhiteSpace($workspaceId) -or $_.customerId -eq $workspaceId)
    } | Select-Object -First 1

    if (-not $match) {
        return $null
    }

    return [pscustomobject]@{
        SubscriptionId  = [string]$match.subscriptionId
        ResourceGroup   = [string]$match.resourceGroup
        WorkspaceName   = [string]$match.name
        WorkspaceId     = [string]$match.customerId
        RetentionInDays = if ($null -ne $match.retentionInDays) { [int]$match.retentionInDays } else { $null }
        ResourceId      = [string]$match.id
        Location        = [string]$match.location
        AutoDiscovered  = $true
    }
}
