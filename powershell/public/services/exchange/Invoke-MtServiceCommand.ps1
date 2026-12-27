function Invoke-MtServiceCommand {
    <#
    .SYNOPSIS
    Runs a read-only Exchange Online, Security & Compliance, Teams or SharePoint Online cmdlet over REST, with
    no PowerShell module.

    .DESCRIPTION
    Sends the cmdlet to the service's admin REST API, the API the ExchangeOnlineManagement module uses itself,
    with the token kept by Set-MtServiceToken. A Teams Get-Cs cmdlet that reads a policy type is sent to the
    Teams configuration API the MicrosoftTeams module uses, and takes only -Identity. For SharePoint Online,
    Get-SPOTenant (or Get-PnPTenant) reads the tenant settings from the SharePoint admin REST API, as the API
    sends them, and takes no parameters. Results are cached for the session like every other Maester
    read, so a run reports on one snapshot of the tenant.

    Only Get- and Test- cmdlets run: Maester reads configuration and never changes it.

    By default the output is objects shaped like the module's: typed values (Guid, DateTime, TimeSpan,
    hashtables) and no annotations. -Raw returns the JSON of each page exactly as the service sent it
    (for Teams, every policy of the type, whatever -Identity says).

    .PARAMETER Service
    ExchangeOnline, SecurityCompliance, Teams or SharePointOnline.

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
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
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

    # Teams returns every policy of a type in one read; -Identity picks one from it, as the cmdlet does.
    $identity = $null
    if ($Service -eq 'Teams') {
        if (-not (Get-MtTeamsConfigurationType -Command $Command)) {
            throw "$Command has no REST form that Maester knows. Read it through the MicrosoftTeams module."
        }
        $unsupported = @($Parameters.Keys | Where-Object { $_ -ne 'Identity' })
        if ($unsupported) { throw "$Command over REST takes only -Identity, not $($unsupported -join ', ')." }
        $identity = [string]$Parameters['Identity']
        $Parameters = @{}
    } elseif ($Service -eq 'SharePointOnline') {
        if (-not (Get-MtSpoRestPath -Command $Command)) {
            throw "$Command has no REST form that Maester knows. Read it through PnP.PowerShell."
        }
        if ($Parameters.Count) { throw "$Command over REST takes no parameters." }
    }

    # The key holds the parameters in a fixed order, so the same read is cached once.
    $sorted = [ordered]@{}
    foreach ($name in ($Parameters.Keys | Sort-Object)) { $sorted[$name] = $Parameters[$name] }
    # SharePoint commands that read the same resource (Get-PnPTenant, Get-SPOTenant) share one cache entry.
    $cacheCommand = if ($Service -eq 'SharePointOnline') { Get-MtSpoRestPath -Command $Command } else { $Command }
    $key = '{0}|{1}|{2}' -f $Service, $cacheCommand.ToLowerInvariant(), ($sorted | ConvertTo-Json -Depth 10 -Compress)

    if (-not $__MtSession.ServiceCache) { $__MtSession.ServiceCache = @{} }
    if ($__MtSession.ServiceCache.ContainsKey($key)) {
        Write-Verbose "$Command ($Service) in cache."
        if ($__MtSession.RunEvents) {
            $eventService, $eventMethod = switch ($Service) {
                'Teams' { 'Teams', 'GET' }
                'SharePointOnline' { 'SharePoint', 'GET' }
                default { 'Exchange', 'POST' }
            }
            Send-MtRunRequestEvent -Service $eventService -Method $eventMethod -Path $Command -FromCache
        }
        $pages = $__MtSession.ServiceCache[$key]
    } else {
        Write-Verbose "$Command ($Service) not in cache, requesting over REST."
        $pages = Invoke-MtServiceTransport -Connection $connection -Command $Command -Parameters $Parameters
        $__MtSession.ServiceCache[$key] = $pages
    }

    # A copy, so a caller that changes the array does not change the cached pages.
    if ($Raw) { return , ([string[]]$pages.Clone()) }
    # Decoded on every read, so a caller that changes an object does not change what the next caller sees.
    # One object per row down the pipeline, as the module's cmdlets send them, not one array.
    $rows = ConvertFrom-MtServiceJson -Page $pages
    if ($identity) {
        # A Teams policy's Identity is Global, Tag:<name> or a type-specific form; -Identity takes the name alone too.
        $rows = @($rows | Where-Object { [string]$_.Identity -eq $identity -or [string]$_.Identity -eq "Tag:$identity" })
    }
    return $rows
}
