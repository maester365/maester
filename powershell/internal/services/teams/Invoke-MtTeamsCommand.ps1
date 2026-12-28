function Invoke-MtTeamsCommand {
    <#
    .SYNOPSIS
    Runs a MicrosoftTeams Get-Cs cmdlet over REST when Maester has a Teams token, and through the module
    otherwise.

    .DESCRIPTION
    With a Teams token (Set-MtServiceToken -Service Teams) the policy types that Get-MtTeamsConfigurationType
    knows are read over REST and cached for the session (Invoke-MtServiceCommand). When the REST call fails
    and the module's command is loaded, the module answers instead and Maester warns, because the REST API is
    not documented and can change. A cmdlet with no REST form, or a session without a Teams token, runs
    through the module as before.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidatePattern('^Get-Cs[A-Za-z0-9]+$')]
        [string] $Command,

        # The policy to return, such as Global. All policies when not given.
        [Parameter()]
        [string] $Identity
    )

    $parameters = @{}
    if ($Identity) { $parameters['Identity'] = $Identity }

    if ((Get-MtTeamsConfigurationType -Command $Command) -and (Test-MtServiceRestUsable -Service Teams -ModuleCommand $Command)) {
        try {
            return Invoke-MtServiceCommand -Service Teams -Command $Command -Parameters $parameters
        } catch {
            if (-not (Get-Command -Name $Command -ListImported -ErrorAction SilentlyContinue)) { throw }
            Write-Warning "$Command failed over REST, so Maester read it through the module. $($_.Exception.Message)"
        }
    }

    $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
    $answered = $false
    try {
        $response = & $Command @parameters -ErrorAction Stop
        $answered = $true
    } finally {
        if ($requestClock) { Send-MtRunRequestEvent -Service Teams -Method PS -Path $Command -Failed:(-not $answered) -Clock $requestClock }
    }
    return $response
}
