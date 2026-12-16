function Assert-MtGitHubConfiguredOrganization {
    <#
    .SYNOPSIS
    Internal: Throws when the GitHubOrganization setting names another organization than the connected one.

    .DESCRIPTION
    GitHubOrganization is a connection setting. When it is set, it must match the organization that
    Connect-MtGitHub connected to, so a check never reports one organization's evidence under another's name.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $configured = Get-MtSetting -Name GitHubOrganization -Verbose:$false
    if ($null -ne $configured -and $configured -isnot [string]) {
        throw 'GitHubOrganization must be a string.'
    }
    if (-not [string]::IsNullOrWhiteSpace($configured) -and $configured.Trim() -ne $__MtSession.GitHubConnection.Organization) {
        throw 'GitHubOrganization does not match the connected organization. Reconnect to the intended target.'
    }
}
