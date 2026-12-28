function Test-MtGraphAppOnlyContext {
    <#
    .SYNOPSIS
    Tells whether a Microsoft Graph connection acts as an application (no signed-in user).

    .DESCRIPTION
    Get-MgContext reports AuthType AppOnly for a certificate or secret sign-in, but UserProvidedAccessToken for a
    connection made with an access token, whichever kind the token is. Such a connection is taken as app-only when it
    names no account: the SDK fills Account from the user claim of a delegated token.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The context from Get-MgContext.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Context
    )

    if (-not $Context) { return $false }
    switch ([string]$Context.AuthType) {
        'AppOnly' { return $true }
        'UserProvidedAccessToken' { return [string]::IsNullOrWhiteSpace([string]$Context.Account) }
        default { return $false }
    }
}
