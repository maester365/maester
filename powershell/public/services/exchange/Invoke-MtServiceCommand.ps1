function Invoke-MtServiceCommand {
    <#
    .SYNOPSIS
    Runs a read-only Exchange Online or Security & Compliance cmdlet over REST, with no PowerShell module.

    .DESCRIPTION
    Sends the cmdlet to the service's admin REST API, the API the ExchangeOnlineManagement module uses itself,
    with the token kept by Set-MtServiceToken. Results are cached for the session like every other Maester
    read, so a run reports on one snapshot of the tenant.

    Only Get- and Test- cmdlets run: Maester reads configuration and never changes it.

    By default the output is objects shaped like the module's: typed values (Guid, DateTime, TimeSpan,
    hashtables) and no annotations. -Raw returns the JSON of each page exactly as the service sent it.

    .PARAMETER Service
    ExchangeOnline or SecurityCompliance.

    .PARAMETER Command
    The cmdlet to run, such as Get-AcceptedDomain.

    .PARAMETER Parameters
    The cmdlet's parameters. A switch is $true.

    .PARAMETER Raw
    Return the JSON text of each page instead of objects.

    .EXAMPLE
    Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-OrganizationConfig

    Returns the organization configuration.

    .EXAMPLE
    Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-Mailbox -Parameters @{ RecipientTypeDetails = 'SharedMailbox'; ResultSize = 'Unlimited' }

    Returns every shared mailbox.

    .LINK
    https://maester.dev/docs/commands/Invoke-MtServiceCommand
    #>
    [CmdletBinding()]
    [OutputType([object[]], [string[]])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance')]
        [string] $Service,

        [Parameter(Mandatory, Position = 0)]
        [ValidatePattern('^(Get|Test)-[A-Za-z0-9]+$')]
        [string] $Command,

        [Parameter()]
        [hashtable] $Parameters = @{},

        [Parameter()]
        [switch] $Raw
    )

    $connection = Get-MtServiceConnection -Service $Service
    if (-not $connection) {
        throw "Maester has no REST connection to $Service. Run Set-MtServiceToken -Service $Service first."
    }

    # The key holds the parameters in a fixed order, so the same read is cached once.
    $sorted = [ordered]@{}
    foreach ($name in ($Parameters.Keys | Sort-Object)) { $sorted[$name] = $Parameters[$name] }
    $key = '{0}|{1}|{2}' -f $Service, $Command.ToLowerInvariant(), ($sorted | ConvertTo-Json -Depth 10 -Compress)

    if (-not $__MtSession.ServiceCache) { $__MtSession.ServiceCache = @{} }
    if ($__MtSession.ServiceCache.ContainsKey($key)) {
        Write-Verbose "$Command ($Service) in cache."
        if ($__MtSession.RunEvents) { Send-MtRunRequestEvent -Service Exchange -Method POST -Path $Command -FromCache }
        $pages = $__MtSession.ServiceCache[$key]
    } else {
        Write-Verbose "$Command ($Service) not in cache, requesting over REST."
        $pages = Invoke-MtServiceTransport -Connection $connection -Command $Command -Parameters $Parameters
        $__MtSession.ServiceCache[$key] = $pages
    }

    if ($Raw) { return , $pages }
    # Decoded on every read, so a caller that changes an object does not change what the next caller sees.
    # One object per row down the pipeline, as the module's cmdlets send them, not one array.
    $rows = ConvertFrom-MtServiceJson -Page $pages
    return $rows
}
