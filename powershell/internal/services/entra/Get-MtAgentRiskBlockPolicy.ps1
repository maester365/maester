function Get-MtAgentRiskBlockPolicy {
    <#
    .SYNOPSIS
    Finds enabled policies that block high-risk agents and identifies exclusions that narrow their scope.
    #>
    [CmdletBinding()]
    param(
        [string[]] $Resource = @('All'),
        [switch] $RequireAllClientTypes
    )

    foreach ($policy in (Get-MtConditionalAccessPolicy -ErrorAction Stop)) {
        if ($policy.state -ne 'enabled') { continue }
        $conditions = $policy.conditions
        $agents = $conditions.clientApplications
        $apps = $conditions.applications

        # The preview API can return comma-separated values instead of arrays.
        if ($RequireAllClientTypes) {
            if ('all' -notin $conditions.clientAppTypes) { continue }
            $risks = @((@($conditions.agentIdRiskLevels) -join ',') -split ',' | ForEach-Object { $_.Trim() })
            $targets = @((@($apps.includeApplications) -join ',') -split ',' | ForEach-Object { $_.Trim() })
            $included = @((@($agents.includeAgentIdServicePrincipals) -join ',') -split ',' | ForEach-Object { $_.Trim() })
            if ('high' -notin $risks -or 'block' -notin $policy.grantControls.builtInControls) { continue }
        } else {
            # Preserve MT.1181's existing matching and resource requirements.
            if (-not ($conditions.agentIdRiskLevels -match 'high') -or -not ($policy.grantControls.builtInControls -match 'block')) { continue }
            $targets = @($apps.includeApplications)
            $included = @($agents.includeAgentIdServicePrincipals)
        }
        if ('All' -notin $included -or -not ($targets | Where-Object { $_ -in $Resource })) { continue }

        $limits = @(
            if ($agents.excludeAgentIdServicePrincipals | Where-Object { $_ }) { 'agent exclusion' }
            if ($agents.agentIdServicePrincipalFilter) { 'agent filter' }
            if ($apps.excludeApplications | Where-Object { $_ }) { 'resource exclusion' }
            if ($apps.applicationFilter) { 'resource filter' }
        )
        [pscustomobject]@{ Policy = $policy; Limits = $limits }
    }
}
