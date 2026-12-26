function Clear-MtGraphCache {
    <#
    .SYNOPSIS
    Resets the local cache of Graph API calls. Use this if you need to force a refresh of the cache in the current session.

    .DESCRIPTION
    By default all graph responses are cached and re-used for the duration of the session.

    Use this function to clear the cache and force a refresh of the data from Microsoft Graph.
    .DESCRIPTION
    By default all graph responses are cached and re-used for the duration of the session.

    Use this function to clear the cache and force a refresh of the data from Microsoft Graph.

    .EXAMPLE
    Clear-MtGraphCache

    This example clears the cache of all Graph API calls.

    .LINK
    https://maester.dev/docs/commands/Clear-MtGraphCache
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='Setting module level variable')]
    [CmdletBinding()]
    param()

    Write-Verbose -Message "Clearing the results cached from Graph API calls in this session"

    $__MtSession.GraphCache = @{}
    # The requests Graph answered with 404 belong to the cache that was just replaced.
    $__MtSession.GraphNotFoundCache = $null
    # The backup types read in this session: once the cache is gone, the next backup run may read them incrementally again.
    $__MtSession.BackupDeltaRead = @{}
}
