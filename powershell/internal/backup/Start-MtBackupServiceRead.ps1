function Start-MtBackupServiceRead {
    <#
    .SYNOPSIS
    Internal: Starts the REST reads of a backup's cmdlet entries in the background, so they run while Backup-MtTenant
    reads the Graph types.

    .DESCRIPTION
    Exchange Online, Security & Compliance and Teams answer each cmdlet in seconds, and Security & Compliance can take
    a minute for one. Read one after another they would add minutes to a backup, so each service gets a pool of
    -ThrottleLimit runspaces that sends the reads through Invoke-MtServiceTransport, the same transport
    Invoke-MtServiceCommand uses, with the connection Set-MtServiceToken kept. Backup-MtTenant takes each result
    when it reaches the type (Receive-MtBackupServiceRead) and disposes the pools at the end (Stop-MtBackupServiceRead).

    Security & Compliance finds the tenant's regional host on the first request of a connection
    (Resolve-MtComplianceEndpoint), which changes the connection. Until that first read has finished, the other
    reads of the service wait for it, so they never race to change it.

    Returns the handle: a hashtable with the pools and, by type, the running read. An entry whose read is already in
    the session cache, or whose service has no connection, is not started.

    .EXAMPLE
    $reads = Start-MtBackupServiceRead -Entry $selected

    Starts the reads of the cmdlet entries among the selected types.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts reads only.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The selected catalogue entries. Only the cmdlet entries are read.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Entry,

        # The reads that run at the same time against one service.
        [Parameter()]
        [ValidateRange(1, 16)]
        [int] $ThrottleLimit = 4
    )

    $handle = @{ Pools = [System.Collections.Generic.List[object]]::new(); Reads = @{}; Events = [System.Collections.Generic.List[object]]::new() }
    $byService = [ordered]@{}
    foreach ($item in $Entry) {
        $service = Get-MtBackupServiceConnectionName -Entry $item
        if (-not $service) { continue }
        if (-not $byService.Contains($service)) { $byService[$service] = [System.Collections.Generic.List[object]]::new() }
        $byService[$service].Add($item)
    }
    if ($byService.Count -eq 0) { return $handle }

    # The functions the transport calls, defined in each runspace. The pools run nothing else.
    $functionNames = 'Invoke-MtServiceTransport', 'New-MtServiceError', 'Get-MtTeamsConfigurationType', 'Get-MtSpoRestPath', 'Resolve-MtComplianceEndpoint', 'ConvertTo-MtRegionalEndpoint'
    $sessionState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    foreach ($name in $functionNames) {
        $definition = (Get-Command -Name $name -CommandType Function -ErrorAction Stop).Definition
        $sessionState.Commands.Add([System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name, $definition))
    }
    $script = {
        param($Connection, [string] $Command, [hashtable] $Parameters, $WaitFor, $Signal)
        try {
            if ($WaitFor) { $null = $WaitFor.Wait([timespan]::FromMinutes(15)) }
            , (Invoke-MtServiceTransport -Connection $Connection -Command $Command -Parameters $Parameters)
        } finally {
            if ($Signal) { $Signal.Set() }
        }
    }

    foreach ($service in $byService.Keys) {
        try {
            $connection = Get-MtServiceConnection -Service $service
        } catch {
            # An expired token: each type of the service reports it when Backup-MtTenant reaches it.
            continue
        }
        if (-not $connection) { continue }
        $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $ThrottleLimit, $sessionState, $Host)
        $pool.Open()
        $handle.Pools.Add($pool)
        $regionKnown = $null
        if ($connection.PSObject.Properties['ResolveRegion'] -and $connection.ResolveRegion) {
            $regionKnown = [System.Threading.ManualResetEventSlim]::new($false)
            $handle.Events.Add($regionKnown)
        }
        $first = $true
        foreach ($item in $byService[$service]) {
            $parameters = @{}
            if ($item.source.parameters) { foreach ($parameter in $item.source.parameters.PSObject.Properties) { $parameters[$parameter.Name] = $parameter.Value } }
            $key = Get-MtServiceCacheKey -Service $service -Command ([string]$item.source.command) -Parameters $parameters
            if ($__MtSession.ServiceCache -and $__MtSession.ServiceCache.ContainsKey($key)) { continue }
            $powershell = [powershell]::Create()
            $powershell.RunspacePool = $pool
            $null = $powershell.AddScript($script).AddArgument($connection).AddArgument([string]$item.source.command).AddArgument($parameters)
            if ($regionKnown -and $first) {
                $null = $powershell.AddArgument($null).AddArgument($regionKnown)
            } elseif ($regionKnown) {
                $null = $powershell.AddArgument($regionKnown).AddArgument($null)
            }
            $first = $false
            $handle.Reads[[string]$item.type] = @{ PowerShell = $powershell; Async = $powershell.BeginInvoke(); Key = $key }
        }
    }
    Write-Verbose "Backup: started $($handle.Reads.Count) Exchange Online, Security & Compliance and Teams read(s) in the background."
    return $handle
}
