function Get-MtCisConditionalAccessExcludedApplication {
    <#
    .SYNOPSIS
        Returns the applications that a Conditional Access policy takes out of its scope.

    .DESCRIPTION
        Lists the IDs in conditions.applications.excludeApplications. An application filter in exclude mode also takes
        applications out of scope, so it is returned as 'application filter (exclude mode)'.

    .PARAMETER Policy
        A Conditional Access policy as returned by Get-MtConditionalAccessPolicy.

    .EXAMPLE
        Get-MtCisConditionalAccessExcludedApplication -Policy $policy

        Returns nothing when the policy excludes no application.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [object] $Policy
    )

    $applications = $Policy.conditions.applications
    $excluded = [System.Collections.Generic.List[string]]::new()
    foreach ($id in @($applications.excludeApplications | Where-Object { $_ })) { $excluded.Add([string]$id) }
    if ($applications.applicationFilter.mode -eq 'exclude' -and $applications.applicationFilter.rule) {
        $excluded.Add('application filter (exclude mode)')
    }

    return [string[]]$excluded.ToArray()
}
