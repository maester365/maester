function Get-MtGitHubOrganizationOwner {
    <#
    .SYNOPSIS
    Internal: Lists the owners of the connected GitHub organization, with collection metadata.

    .DESCRIPTION
    Reads every page of GET /orgs/{org}/members?role=admin through the session cache and returns the
    Invoke-MtGitHubRequest metadata envelope, so callers can tell a complete list from a partial one.
    #>
    [CmdletBinding()]
    param()

    if ($null -eq $__MtSession.GitHubConnection -or
        $__MtSession.GitHubConnection.Connected -ne $true) {
        throw "Not connected to GitHub. Call Connect-MtGitHub first."
    }

    $encodedOrg = [System.Uri]::EscapeDataString($__MtSession.GitHubConnection.Organization)
    Invoke-MtGitHubRequest -RelativeUri "/orgs/$encodedOrg/members?role=admin" -Paginate -IncludeMetadata
}
