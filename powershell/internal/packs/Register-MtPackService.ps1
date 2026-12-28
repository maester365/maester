function Register-MtPackService {
    <#
    .SYNOPSIS
    Adds the connectors of the packs that passed the loader gate to the service registry (Maester Packs design, section 6.3).

    .DESCRIPTION
    Each connector becomes a service entry with Probe set to its own service name, so everything the engine
    does with a service works for it unchanged: [MaesterTest(Service = 'CNT.GoogleWorkspace')] validates,
    the gate gives Skipped with ServiceNotConnected (or NotRun with OptInServiceNotConnected when the
    connector says OptIn), and a test whose pack is missing gets ServiceNotRegistered. The entry also keeps
    Pack (the pack row), Connector (its manifest entry), DisplayName and Platform.

    The settings those packs declare (Settings in maester-pack.json) are added to the settings registry in the
    same way, so the config is checked against them, Get-MtSetting returns their defaults and a pack test can
    bind one with [MaesterParameter(Setting = 'Namespace.Key')].

    Both registries are rebuilt from the given pack set each time, so a pack that is no longer installed or
    allowed loses its services and settings. Returns the service names registered.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $PackSet
    )

    $services = @{}
    $settings = @{}
    foreach ($pack in ($PackSet | Where-Object { $_.Status -eq 'Ready' -and $_.Manifest })) {
        if ($pack.Manifest.PSObject.Properties['Settings'] -and $pack.Manifest.Settings) {
            foreach ($p in $pack.Manifest.Settings.PSObject.Properties) {
                if ($settings.ContainsKey($p.Name)) { Write-Warning "The setting $($p.Name) is declared by both $($settings[$p.Name].Pack) and $($pack.Id); the declaration of $($settings[$p.Name].Pack) is used."; continue }
                $entry = @{ Pack = [string]$pack.Id }
                foreach ($field in $p.Value.PSObject.Properties) { $entry[$field.Name] = $field.Value }
                if (-not $entry.ContainsKey('Default')) { $entry['Default'] = $null }
                $entry['Sensitive'] = [bool]($entry.ContainsKey('Sensitive') -and $entry['Sensitive'])
                $settings[$p.Name] = $entry
            }
        }
        foreach ($c in $pack.Manifest.Connectors) {
            $name = [string]$c.Service
            if ($services.ContainsKey($name)) { Write-Warning "The service $name is provided by both $($services[$name].Pack.Id) and $($pack.Id); the connector of $($services[$name].Pack.Id) is used."; continue }
            $services[$name] = @{
                Probe          = $name
                OptIn          = [bool]($c.PSObject.Properties['OptIn'] -and $c.OptIn)
                RunspaceBound  = $true
                LegacySkipCode = 'Custom'
                Aliases        = @()
                Pack           = $pack
                Connector      = $c
                DisplayName    = if ($c.PSObject.Properties['DisplayName'] -and $c.DisplayName) { [string]$c.DisplayName } else { $name }
                Platform       = if ($c.PSObject.Properties['Platform'] -and $c.Platform) { [string]$c.Platform } else { $null }
            }
        }
    }
    $script:__MtPackServices = $services
    $script:__MtLayeredServiceRegistry = $null
    $script:__MtPackSettings = $settings
    $script:__MtLayeredSettingRegistry = $null
    [string[]]@($services.Keys | Sort-Object)
}

function Initialize-MtPackSet {
    <#
    .SYNOPSIS
    Runs the loader gate for the current folder's packs and registers their connectors; returns the pack set.

    .DESCRIPTION
    Used by the commands that reach pack connectors outside a run (Connect-Maester, Disconnect-Maester,
    Test-MtConnection, Get-MtTenantContext, Get-MtConnector). The config and lock file are found from the
    current folder, as Invoke-Maester finds them. Any failure is a warning and an empty set: a broken pack
    must never stop Microsoft 365 connections.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]], [System.Array])]
    param(
        [Parameter()] [string] $PackLock,
        # The folder config discovery starts from; the current folder by default.
        [Parameter()] [string] $Path,
        [Parameter()] [AllowNull()] [object] $RunConfig,
        # Pack IDs or codes: run only these packs (Invoke-Maester -Pack).
        [Parameter()] [AllowEmptyCollection()] [string[]] $Select = @(),
        # A run: installed packs run only when named (Resolve-MtPackSet -NamedOnly).
        [Parameter()] [switch] $NamedOnly
    )

    if (-not $Path) { $Path = (Get-Location).Path }
    try {
        if (-not $RunConfig) { $RunConfig = Resolve-MtRunConfig -Path $Path -WarningAction SilentlyContinue }
        $set = @(Resolve-MtPackSet -RunConfig $RunConfig -LockPath (Resolve-MtPackLockPath -PackLock $PackLock -Path $Path).LockPath -Select $Select -NamedOnly:$NamedOnly)
        $null = Register-MtPackService -PackSet $set
        $script:__MtPackSet = $set
        $set
    } catch {
        Write-Warning "Installed packs could not be read: $($_.Exception.Message)"
        $script:__MtPackSet = @()
        $null = Register-MtPackService -PackSet @()
        @()
    }
}

function Invoke-MtPackConnector {
    <#
    .SYNOPSIS
    Calls one function of a pack connector (Connect, Test, Disconnect, Describe or Renew) inside its pack (Maester Packs design, section 6.1).

    .DESCRIPTION
    The pack's module is loaded through the loader gate's result (Import-MtPackModule) and the function is
    called inside it, so it reaches its own helpers. -Setting is splatted, keeping only the parameters the
    function has. Returns what the function returns; throws with its error. A connector that has no such
    function (an optional one) returns $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Service,
        [Parameter(Mandatory)] [ValidateSet('Connect', 'Test', 'Disconnect', 'Describe', 'Renew')] [string] $Function,
        [Parameter()] [hashtable] $Setting = @{}
    )

    $entry = (Get-MtServiceRegistry).Services[$Service]
    if (-not $entry -or -not $entry.ContainsKey('Pack')) { throw "No installed pack provides the service $Service." }
    $c = $entry.Connector
    if (-not ($c.PSObject.Properties[$Function] -and $c.$Function)) { return $null }
    $module = Import-MtPackModule -Pack $entry.Pack -PackSet @($script:__MtPackSet)
    $name = [string]$c.$Function
    $previous = $script:__MtActivePackService
    $script:__MtActivePackService = $Service
    try {
        & $module {
            param($__name, $__setting, $__function)
            $command = Get-Command -Name $__name -CommandType Function -ErrorAction Stop
            $bound = @{}
            foreach ($k in $__setting.Keys) { if ($command.Parameters.ContainsKey($k)) { $bound[$k] = $__setting[$k] } }
            if ($__function -in 'Connect', 'Test', 'Renew', 'Disconnect') {
                # Stop inside the pack's module and catch errors even if the connector specifies -ErrorAction Continue.
                $ErrorActionPreference = 'Stop'
                & $command @bound 2>&1 | ForEach-Object {
                    if ($_ -is [System.Management.Automation.ErrorRecord]) {
                        # Native tools use stderr for progress and sign-in prompts. Keep these lines out of the probe result.
                        if ($_.Exception -is [System.Management.Automation.RemoteException] -and
                            $_.FullyQualifiedErrorId -in 'NativeCommandError', 'NativeCommandErrorMessage') {
                            Write-Information -MessageData $_.Exception.Message -InformationAction Continue
                            return
                        }
                        throw $_
                    }
                    ,$_
                }
            } else {
                & $command @bound
            }
        } $name $Setting $Function
    } finally {
        $script:__MtActivePackService = $previous
    }
}

function Test-MtPackConnection {
    <#
    .SYNOPSIS
    Returns whether a pack connector's service is connected: its Test function, renewed first when its token is about to expire (section 6.5).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [string] $Service)

    $state = if ($__MtSession.PackConnections) { $__MtSession.PackConnections[$Service] } else { $null }
    try {
        if ($state -and $state.Value -is [System.Collections.IDictionary] -and $state.Value.Contains('ExpiresOn') -and $state.Value['ExpiresOn']) {
            $expires = [datetime]$state.Value['ExpiresOn']
            if ($expires.ToUniversalTime() -lt [datetime]::UtcNow.AddMinutes(10)) { $null = Invoke-MtPackConnector -Service $Service -Function Renew }
        }
        # A non-empty string like 'False' and any multi-item array would cast to true.
        $result = @(Invoke-MtPackConnector -Service $Service -Function Test)
        $result.Count -eq 1 -and $result[0] -is [bool] -and $result[0]
    } catch {
        Write-Verbose "The connector of $Service failed its connection test."
        $false
    }
}
