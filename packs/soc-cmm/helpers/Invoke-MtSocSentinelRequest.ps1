function Invoke-MtSocSentinelRequest {
    <#
    .SYNOPSIS
    Issues a read-only GET request to the Microsoft Sentinel (Microsoft.SecurityInsights) ARM API.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Workspace,

        [Parameter(Mandatory)]
        [string] $RelativePath,

        [Parameter()]
        [string] $ApiVersion = '2024-03-01'
    )

    $trimmed = $RelativePath.TrimStart('/')
    $uri = "subscriptions/$($Workspace.SubscriptionId)/resourceGroups/$($Workspace.ResourceGroup)/providers/Microsoft.OperationalInsights/workspaces/$($Workspace.WorkspaceName)/providers/Microsoft.SecurityInsights/$trimmed"
    $response = Invoke-MtAzureRequest -RelativeUri $uri -ApiVersion $ApiVersion
    if ($null -eq $response) { return $null }
    if ($response.PSObject.Properties['value']) {
        return , @($response.value)
    }
    return $response
}
