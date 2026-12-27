function Invoke-MtExoCommand {
    <#
    .SYNOPSIS
    Runs an Exchange Online or Security & Compliance cmdlet with parameters, over REST when Maester has a token
    for the service and through the module otherwise.

    .DESCRIPTION
    Get-MtExo serves the reads that take no input from a fixed table. A read that takes input, such as a domain
    or a recipient, uses this instead, so that it too works without the ExchangeOnlineManagement module.

    Over REST the read is cached for the session (Invoke-MtServiceCommand). When the REST call fails and the
    module's command is loaded, the module answers instead and Maester warns, because the REST API is not
    documented and can change. Without a REST connection the module's command runs as before.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidatePattern('^(Get|Test)-[A-Za-z0-9]+$')]
        [string] $Command,

        [Parameter()]
        [hashtable] $Parameters = @{},

        [Parameter()]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance')]
        [string] $Service = 'ExchangeOnline'
    )

    if (Test-MtServiceRestUsable -Service $Service -ModuleCommand $Command) {
        try {
            return Invoke-MtServiceCommand -Service $Service -Command $Command -Parameters $Parameters
        } catch {
            if (-not (Get-Command -Name $Command -ListImported -ErrorAction SilentlyContinue)) { throw }
            Write-Warning "$Command failed over REST, so Maester read it through the module. $($_.Exception.Message)"
        }
    }

    $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
    $answered = $false
    try {
        $response = & $Command @Parameters -ErrorAction Stop
        $answered = $true
    } finally {
        if ($requestClock) { Send-MtRunRequestEvent -Service Exchange -Method PS -Path $Command -Failed:(-not $answered) -Clock $requestClock }
    }
    return $response
}
