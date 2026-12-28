function Test-MtConnection {
    <#
    .SYNOPSIS
    Checks if the current session is connected to the specified service. Use -Verbose to see the connection status for each service.

    .DESCRIPTION
    Tests the connection for each service and returns $true if the session is connected to the specified service.

    .PARAMETER Service
    The service to check the connection for. Valid values are 'ActiveDirectory', 'All', 'Azure', 'AzureDevOps', 'ExchangeOnline', 'GitHub', 'Graph', 'SecurityCompliance' (or 'EOP'), 'SharePointOnline', and 'Teams', and the service of an installed Maester Pack's connector, such as CNT.GoogleWorkspace (Get-MtConnector lists them). The default Boolean check is for Microsoft Graph. When -Details is used without -Service, all services are checked and summarized.

    Active Directory and GitHub require an explicit connection before testing; unlike other services they have no auto-detection. Active Directory is not included in -Service All. GitHub is not included in -Service All. Their current session state is included in the default -Details summary.

    .PARAMETER Details
    Return connection details instead of just a Boolean value. When -Service is omitted, the summary includes all default and opt-in services. Microsoft Graph details include the scopes in the current context and any required Maester scopes that are missing.

    .EXAMPLE
    Test-MtConnection -Service All

    Checks if the current session is connected to all Microsoft 365 services including Azure, Microsoft Graph, Exchange Online, Exchange Online Protection (SecurityCompliance), SharePoint Online (PnP or REST), and Microsoft Teams. Returns a Boolean value.

    .EXAMPLE
    Test-MtConnection -Details

    Returns a connection summary for all supported services. Default services are listed first, followed by the opt-in Active Directory and GitHub services.

    .EXAMPLE
    Test-MtConnection -Service Azure

    Checks if the current session is connected to Azure and returns a Boolean result.

    .EXAMPLE
    Test-MtConnection -Service ActiveDirectory

    Checks whether Connect-Maester -Service ActiveDirectory completed successfully in this session.

    .EXAMPLE
    Test-MtConnection -Service GitHub

    Checks if the current session is connected to GitHub and returns a Boolean result.
    Returns $false if Connect-MtGitHub has not been called in this session.

    .LINK
    https://maester.dev/docs/commands/Test-MtConnection
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', 'AvoidUsingWriteHost', Justification = 'Sending colorful output to host in addition to rich object output.')]
    param(
        # Checks if the current session is connected to the specified service
        # Maester's own services, or the service of an installed Maester Pack's connector.
        [Parameter(Position = 0)]
        [string[]]$Service = 'Graph',

        # Return the full details of the connections
        [Parameter()]
        [switch]$Details
    )

    begin {
        $requested = Resolve-MtRequestedService -Service $Service -BuiltIn 'ActiveDirectory', 'All', 'Azure', 'AzureDevOps', 'ExchangeOnline', 'EOP', 'GitHub', 'Graph', 'SecurityCompliance', 'SharePointOnline', 'Teams'
        $packServices = @($requested.Pack)
        $ServicesToCheck = if ($Details.IsPresent -and -not $PSBoundParameters.ContainsKey('Service')) {
            @('All', 'ActiveDirectory', 'GitHub')
        } else {
            @($requested.BuiltIn)
        }
        # The summary also lists the services of the installed packs.
        if ($Details.IsPresent -and -not $PSBoundParameters.ContainsKey('Service')) {
            $registry = (Get-MtServiceRegistry).Services
            $packServices = @($registry.Keys | Where-Object { $registry[$_].ContainsKey('Pack') } | Sort-Object)
        }

        $MtConnections = [PSCustomObject]@{
            PSTypeName               = 'Maester.Connections'
            ServicesChecked          = $ServicesToCheck
            ActiveDirectory          = $null
            Azure                    = $null
            AzureDevOps              = $null
            GitHub                   = $null
            Graph                    = $null
            GraphScopeDetails        = $null
            ExchangeOnline           = $null
            ExchangeOnlineProtection = $null
            SharePointOnline         = $null
            Teams                    = $null
            # Maester Packs: service -> the connection state its connector kept, or $null.
            Packs                    = [ordered]@{}
            AllConnected             = $false
        }

        # This can potentially be replaced by $MtConnections.AllConnected but all functions that reference this function would need to be updated.
        $ConnectionState = $true
    }

    process {
        #region Active Directory
        if ($ServicesToCheck -contains 'ActiveDirectory') {
            $IsConnected = $false
            if ($null -ne $__MtSession.ADConnection -and $__MtSession.ADConnection.Connected -eq $true) {
                $MtConnections.ActiveDirectory = $__MtSession.ADConnection
                $IsConnected = $true
            }
            Write-Verbose "Active Directory: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Active Directory

        #region Azure
        if ($ServicesToCheck -contains 'Azure' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            try {
                $MtConnections.Azure = Get-AzContext
                $IsConnected = $null -ne ($MtConnections.Azure)
                # Validate that the credentials are still valid
                if ($IsConnected) {
                    $azError = @()
                    Invoke-AzRestMethod -Method GET -Path 'subscriptions?api-version=2022-12-01' -ErrorAction SilentlyContinue -ErrorVariable azError | Out-Null
                    if ($azError.Count -gt 0) {
                        $IsConnected = $false
                        $MtConnections.Azure = $null
                    }
                }
            } catch {
                $IsConnected = $false
                Write-Debug "Azure: $false"
            }
            Write-Verbose "Azure: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Azure

        #region Graph
        if ($ServicesToCheck -contains 'Graph' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false

            try {
                $MtConnections.Graph = Get-MgContext
                $IsConnected = $null -ne ($MtConnections.Graph)
            } catch {
                $MtConnections.Graph = $null
                Write-Debug "Graph connection check failed: $($_.Exception.Message)"
            }

            if ($IsConnected -and $Details.IsPresent) {
                $IncludedScopes = @()

                try {
                    $ScopeComparison = Compare-MtGraphScope `
                        -CurrentScopes $MtConnections.Graph.Scopes
                    $IncludedScopes = $ScopeComparison.IncludedScopes

                    $RequiredScopes = @(Get-MtGraphScope)
                    $ScopeComparison = Compare-MtGraphScope `
                        -CurrentScopes $IncludedScopes `
                        -RequiredScopes $RequiredScopes

                    $MtConnections.GraphScopeDetails = [PSCustomObject]@{
                        PSTypeName       = 'Maester.GraphScopeDetails'
                        EvaluationStatus = 'Succeeded'
                        IncludedScopes   = $ScopeComparison.IncludedScopes
                        RequiredScopes   = $ScopeComparison.RequiredScopes
                        MissingScopes    = $ScopeComparison.MissingScopes
                    }
                } catch {
                    $MtConnections.GraphScopeDetails = [PSCustomObject]@{
                        PSTypeName       = 'Maester.GraphScopeDetails'
                        EvaluationStatus = 'Failed'
                        IncludedScopes   = $IncludedScopes
                        RequiredScopes   = $null
                        MissingScopes    = $null
                    }
                    Write-Debug "Graph scope evaluation failed: $($_.Exception.Message)"
                }
            }

            Write-Verbose "Graph: $IsConnected"

            if (!$IsConnected) {
                $ConnectionState = $false
            }
        }
        #endregion Graph

        #region Exchange Online
        if ($ServicesToCheck -contains 'ExchangeOnline' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            # An Exchange Online connection lives in the session: without the module imported there is none,
            # and asking would only auto-load the module.
            if (Test-MtModuleImported 'ExchangeOnlineManagement') {
                try {
                    # Cache the connection information to avoid multiple calls to Get-ConnectionInformation. See https://github.com/maester365/maester/pull/1207
                    $MtConnections.ExchangeOnline = (Get-MtExo -Request ConnectionInformation | Where-Object { $_.Name -match 'ExchangeOnline' -and $_.state -eq 'Connected' -and -not $_.IsEopSession })
                    $IsConnected = $null -ne ($MtConnections.ExchangeOnline)
                } catch {
                    Write-Debug "Exchange Online: $false"
                }
            }
            if (-not $IsConnected) {
                $restConnection = Get-MtServiceRestConnectionSummary -Service ExchangeOnline
                if ($restConnection) {
                    $MtConnections.ExchangeOnline = $restConnection
                    $IsConnected = $true
                }
            }
            Write-Verbose "Exchange Online: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Exchange Online

        #region Exchange Online Protection (EOP)
        if (($ServicesToCheck -contains 'SecurityCompliance' -or $ServicesToCheck -contains 'EOP') -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            if (Test-MtModuleImported 'ExchangeOnlineManagement') {
                try {
                    # Cache the connection information to avoid multiple calls to Get-ConnectionInformation. See https://github.com/maester365/maester/pull/1207
                    $MtConnections.ExchangeOnlineProtection = (Get-MtExo -Request ConnectionInformation | Where-Object { $_.Name -match 'ExchangeOnline' -and $_.state -eq 'Connected' -and $_.IsEopSession })
                    $IsConnected = $null -ne ($MtConnections.ExchangeOnlineProtection)
                } catch {
                    # Re-test
                    Write-Debug "Security & Compliance: $false"
                }
            }
            if (-not $IsConnected) {
                $restConnection = Get-MtServiceRestConnectionSummary -Service SecurityCompliance
                if ($restConnection) {
                    $MtConnections.ExchangeOnlineProtection = $restConnection
                    $IsConnected = $true
                }
            }
            Write-Verbose "Security & Compliance: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Exchange Online Protection (EOP)

        #region Teams
        if ($ServicesToCheck -contains 'Teams' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            # A Teams connection lives in the session, like Exchange Online.
            if (Test-MtModuleImported 'MicrosoftTeams') {
                try {
                    $MtConnections.Teams = Get-CsTenant
                    $IsConnected = $null -ne ($MtConnections.Teams)
                } catch {
                    # Re-test
                    Write-Debug "Teams: $false"
                }
            }
            if (-not $IsConnected) {
                $restConnection = Get-MtServiceRestConnectionSummary -Service Teams
                if ($restConnection) {
                    $MtConnections.Teams = $restConnection
                    $IsConnected = $true
                }
            }
            Write-Verbose "Teams: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Teams

        #region SharePoint
        if ($ServicesToCheck -contains 'SharePointOnline' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            # A PnP connection lives in the session, like Exchange Online.
            if (Test-MtModuleImported 'PnP.PowerShell') {
                try {
                    $MtConnections.SharePointOnline = Get-PnPConnection
                    $IsConnected = $null -ne ($MtConnections.SharePointOnline)
                } catch {
                    Write-Debug "SharePointOnline: $false"
                }
            }
            if (-not $IsConnected) {
                $restConnection = Get-MtServiceRestConnectionSummary -Service SharePointOnline
                if ($restConnection) {
                    $MtConnections.SharePointOnline = $restConnection
                    $IsConnected = $true
                }
            }
            Write-Verbose "SharePointOnline: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion SharePoint

        #region AzureDevOps
        if ($ServicesToCheck -contains 'AzureDevOps' -or $ServicesToCheck -contains 'All') {
            $IsConnected = $false
            if ($null -ne $__MtSession.AzureDevOpsConnectionCache) {
                # Use cached probe result to avoid re-running the connection check on every test.
                if ($__MtSession.AzureDevOpsConnectionCache -is [string] -and $__MtSession.AzureDevOpsConnectionCache -eq 'NotConnected') {
                    $IsConnected = $false
                } else {
                    $MtConnections.AzureDevOps = $__MtSession.AzureDevOpsConnectionCache
                    $IsConnected = $true
                }
            } else {
                try {
                    if ($null -ne (Get-Command -Name Get-ADOPSConnection -ErrorAction Stop)) {
                        $connection = Get-ADOPSConnection
                        if ($null -ne $connection -and $null -ne $connection['Organization']) {
                            # Get-ADOPSConnection reads ~/.ADOPS/Config.json, which persists across sessions after any
                            # earlier Connect-ADOPS. Confirm a token can still be used before treating it as connected.
                            $organization = [uri]::EscapeDataString($connection['Organization'])
                            Invoke-ADOPSRestMethod -Uri "https://dev.azure.com/$organization/_apis/connectionData" -Method Get -ErrorAction Stop | Out-Null
                            $MtConnections.AzureDevOps = $connection
                            $__MtSession.AzureDevOpsConnectionCache = $connection
                            $IsConnected = $true
                        }
                    }
                } catch {
                    Write-Verbose "AzureDevOps connection check failed: $($_.Exception.Message)"
                }
                if (-not $IsConnected) {
                    # Cache negative result so subsequent calls skip the probe.
                    $__MtSession.AzureDevOpsConnectionCache = 'NotConnected'
                }
            }
            Write-Verbose "AzureDevOps: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion AzureDevOps

        #region GitHub
        if ($ServicesToCheck -contains 'GitHub') {
            $IsConnected = $false
            if ($null -ne $__MtSession.GitHubConnection) {
                if ($__MtSession.GitHubConnection.Connected -eq $true) {
                    $MtConnections.GitHub = $__MtSession.GitHubConnection
                    $IsConnected = $true
                }
            } else {
                # No session state — GitHub requires explicit Connect-MtGitHub (no module auto-detect)
                $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $false; FailureReason = 'NotCalled' }
            }
            Write-Verbose "GitHub: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion GitHub

        #region Maester Packs
        foreach ($packService in $packServices) {
            $IsConnected = Test-MtPackConnection -Service $packService
            $MtConnections.Packs[$packService] = if ($IsConnected -and $__MtSession.PackConnections) { $__MtSession.PackConnections[$packService] } else { $null }
            Write-Verbose "${packService}: $IsConnected"
            if (!$IsConnected) { $ConnectionState = $false }
        }
        #endregion Maester Packs

        $MtConnections.AllConnected = $ConnectionState

    }

    end {
        if ($Details.IsPresent) {
            # Return the full details of all active connections.
            $MtConnections
        } else {
            # Only return a boolean value indicating if all sessions are connected.
            $ConnectionState
        }
    }
}
