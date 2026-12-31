function Get-MtSentinelWorkspaceId {
    <#
    .SYNOPSIS
    Returns the Log Analytics workspace ID that advanced hunting queries should use, or nothing for the primary workspace.

    .DESCRIPTION
    Reads the SentinelWorkspaceId setting. Everything that posts to security/runHuntingQuery uses it, so that a check
    for a table and the query that reads the table go to the same workspace. The setting can be the ID or an object
    with an Id, as every other ID in maester-config.json can.

    .EXAMPLE
    Get-MtSentinelWorkspaceId

    Returns the configured workspace ID as a string, or $null when the setting is blank.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $configured = Get-MtSetting -Name 'SentinelWorkspaceId'
    if ($configured -is [System.Collections.IDictionary]) {
        $configured = $configured['Id']
    } elseif ($configured -is [pscustomobject]) {
        $configured = $configured.Id
    }
    if ([string]::IsNullOrWhiteSpace([string]$configured)) { return $null }

    $workspaceId = [guid]::Empty
    if (-not [guid]::TryParse([string]$configured, [ref]$workspaceId) -or $workspaceId -eq [guid]::Empty) {
        throw "GlobalSettings.SentinelWorkspaceId ('$configured') is not a valid non-empty GUID."
    }
    $workspaceId.ToString()
}
