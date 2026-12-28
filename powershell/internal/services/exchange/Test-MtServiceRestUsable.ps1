function Test-MtServiceRestUsable {
    <#
    .SYNOPSIS
    Says whether a read should go over REST, for the wrappers that fall back to a module.

    .DESCRIPTION
    True when Maester keeps a REST token for the service, false when it keeps none. When the token has expired,
    Get-MtServiceConnection throws; a wrapper whose module command can still answer gets false and a warning, and
    one whose module cannot answer gets the expiry error.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string] $Service,

        # The module cmdlet that can answer instead.
        [Parameter(Mandatory)]
        [string] $ModuleCommand,

        # A caller that must verify which module exports the command handles the fallback itself.
        [switch] $DeferModuleFallback
    )

    try {
        return [bool](Get-MtServiceConnection -Service $Service)
    } catch {
        if ($DeferModuleFallback -or -not (Get-Command -Name $ModuleCommand -ListImported -ErrorAction SilentlyContinue)) { throw }
        Write-Warning "$($_.Exception.Message) Maester read $ModuleCommand through the module."
        return $false
    }
}
