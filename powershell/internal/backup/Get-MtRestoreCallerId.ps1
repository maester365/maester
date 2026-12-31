function Get-MtRestoreCallerId {
    <#
    .SYNOPSIS
    Internal: Returns the object id of the user or service principal that Maester's Graph connection acts as.

    .DESCRIPTION
    A restore never removes the access of the identity running it (a recipe's remove.keepCaller), so it does not lock
    itself or the person running it out. A delegated connection is the signed-in user (GET /me); an app-only connection
    is the app's service principal in the tenant. Graph replay and emulation return the context's objectId. Returns
    $null when the identity cannot be read; the restore then keeps every object it would have checked.

    .EXAMPLE
    Get-MtRestoreCallerId -Context (Get-MgContext)

    Returns the object id of the signed-in user, or of the app for an app-only connection.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The context from Get-MgContext.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Context
    )

    $fixture = Get-MtGraphFixtureContext
    if ($fixture) { return [string]$fixture.ObjectId }
    if (-not $Context) { return $null }
    try {
        if (Test-MtGraphAppOnlyContext -Context $Context) {
            if ([string]::IsNullOrWhiteSpace([string]$Context.ClientId)) { return $null }
            $appId = [uri]::EscapeDataString(([string]$Context.ClientId).Replace("'", "''"))
            $uri = "v1.0/servicePrincipals(appId='$appId')?`$select=id"
        } else {
            $uri = 'v1.0/me?$select=id'
        }
        $id = [string](Invoke-MtGraphTransport -Method GET -Uri $uri -OutputType Json | ConvertFrom-Json).id
        if ([string]::IsNullOrWhiteSpace($id)) { return $null }
        return $id
    } catch {
        Write-Verbose "Could not read the identity Maester is signed in as: $($_.Exception.Message)"
        return $null
    }
}
