function Get-MtSentinelWorkspace {
    <#
    .SYNOPSIS
    Discovers Microsoft Sentinel-onboarded Log Analytics workspaces via Azure Resource Graph.

    .DESCRIPTION
    Queries Azure Resource Graph for SecurityInsights solutions joined to their underlying
    Log Analytics workspaces and returns one object per discovered Sentinel workspace.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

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
    $workspaces = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($row in $discovered) {
        if (-not $row) { continue }
        $workspaces.Add([pscustomobject]@{
                SubscriptionId  = [string]$row.subscriptionId
                ResourceGroup   = [string]$row.resourceGroup
                WorkspaceName   = [string]$row.name
                WorkspaceId     = [string]$row.customerId
                RetentionInDays = if ($null -ne $row.retentionInDays) { [int]$row.retentionInDays } else { $null }
                ResourceId      = [string]$row.id
                Location        = [string]$row.location
            })
    }

    return $workspaces.ToArray()
}
