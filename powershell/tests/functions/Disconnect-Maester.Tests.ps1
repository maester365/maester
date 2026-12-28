BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'Disconnect-Maester - Power Platform session lifecycle' {
    BeforeEach {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        Mock Disconnect-MgGraph -ModuleName Maester {}
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.PowerPlatformConnection = [pscustomobject]@{ Connected = $true }
            $__MtSession.PowerPlatformCache = @{ TenantSettings = 'cached' }
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.PowerPlatformConnection = $null
            $__MtSession.PowerPlatformCache = @{}
        }
    }

    It 'clears connection-held and cached Power Platform state' {
        Disconnect-Maester

        InModuleScope Maester {
            $__MtSession.PowerPlatformConnection | Should -BeNullOrEmpty
            $__MtSession.PowerPlatformCache.Count | Should -Be 0
        }
    }

    It 'preserves Power Platform state when only Disconnect-MtGraph is requested' {
        Disconnect-MtGraph

        InModuleScope Maester {
            $__MtSession.PowerPlatformConnection.Connected | Should -BeTrue
        }
    }
}

Describe 'Disconnect-Maester - Microsoft Fabric session lifecycle' {
    BeforeEach {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        Mock Disconnect-MgGraph -ModuleName Maester {}
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.FabricConnection = [pscustomobject]@{ Connected = $true }
            $__MtSession.FabricCache = @{ TenantSettings = @('cached') }
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.FabricConnection = $null
            $__MtSession.FabricCache = @{}
        }
    }

    It 'clears connection-held and cached Fabric state' {
        Disconnect-Maester

        InModuleScope Maester {
            $__MtSession.FabricConnection | Should -BeNullOrEmpty
            $__MtSession.FabricCache.Count | Should -Be 0
        }
    }

    It 'preserves Fabric state when only Disconnect-MtGraph is requested' {
        Disconnect-MtGraph

        InModuleScope Maester {
            $__MtSession.FabricConnection.Connected | Should -BeTrue
        }
    }
}

Describe 'Disconnect-Maester - Azure DevOps session lifecycle' {
    BeforeAll {
        $script:createdAdoStub = -not (Get-Command Disconnect-ADOPS -ErrorAction SilentlyContinue)
        if ($script:createdAdoStub) {
            function global:Disconnect-ADOPS { [CmdletBinding()] param() }
        }
    }

    AfterAll {
        if ($script:createdAdoStub) { Remove-Item function:global:Disconnect-ADOPS }
    }

    BeforeEach {
        Mock Disconnect-ADOPS -ModuleName Maester {}
        Mock Disconnect-MgGraph -ModuleName Maester {}
        Mock Get-Module -ModuleName Maester { [pscustomobject]@{ Name = 'ADOPS' } } -ParameterFilter { $Name -eq 'ADOPS' }
        InModuleScope Maester {
            $__MtSession.Connections = @('Graph')
            $__MtSession.AzureDevOpsConnectionCache = @{ Organization = 'contoso' }
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.AzureDevOpsConnectionCache = $null
        }
    }

    It 'Disconnects ADOPS with <Command> even after another connect replaces the service list' -ForEach @(
        @{ Command = 'Disconnect-Maester' }
        @{ Command = 'Maester\Disconnect-Maester' }
        @{ Command = 'Disconnect-MtMaester' }
    ) {
        & $Command
        Should -Invoke Disconnect-ADOPS -ModuleName Maester -Times 1 -Exactly
        Test-MtConnection -Service AzureDevOps | Should -BeFalse
    }

    It 'Preserves ADOPS when only Disconnect-MtGraph is requested' {
        Disconnect-MtGraph
        Should -Invoke Disconnect-ADOPS -ModuleName Maester -Times 0 -Exactly
        Test-MtConnection -Service AzureDevOps | Should -BeTrue
    }

    It 'Preserves ADOPS when only the module-qualified Disconnect-MtGraph alias is requested' {
        Maester\Disconnect-MtGraph
        Should -Invoke Disconnect-ADOPS -ModuleName Maester -Times 0 -Exactly
        Test-MtConnection -Service AzureDevOps | Should -BeTrue
    }

    It 'Invalidates the connection probe and warns if the provider disconnect fails' {
        Mock Disconnect-ADOPS -ModuleName Maester { throw 'disconnect failed' }
        Disconnect-Maester -WarningVariable disconnectWarnings -WarningAction SilentlyContinue
        "$disconnectWarnings" | Should -Match 'Disconnect-ADOPS.*disconnect failed'
        Test-MtConnection -Service AzureDevOps | Should -BeFalse
        Should -Invoke Disconnect-MgGraph -ModuleName Maester -Times 1 -Exactly
    }

    It 'Does not load ADOPS just to disconnect' {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        Disconnect-Maester
        Should -Invoke Disconnect-ADOPS -ModuleName Maester -Times 0 -Exactly
        Test-MtConnection -Service AzureDevOps | Should -BeFalse
    }
}

Describe 'Disconnect-Maester - GitHub session lifecycle' {
    BeforeEach {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        Mock Disconnect-MgGraph -ModuleName Maester {}

        InModuleScope Maester {
            $__MtSession.Connections      = @()
            $__MtSession.GitHubConnection = $null
            $__MtSession.GitHubAuthHeader = $null
            $__MtSession.GitHubCache      = @{}
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections      = @()
            $__MtSession.GitHubConnection = $null
            $__MtSession.GitHubAuthHeader = $null
            $__MtSession.GitHubCache      = @{}
        }
    }

    Context 'Default name (Disconnect-Maester)' {
        It 'clears GitHub session state' {
            InModuleScope Maester {
                $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $true; Organization = 'myorg' }
                $__MtSession.GitHubAuthHeader = @{ Authorization = 'Bearer token' }
                $__MtSession.GitHubCache      = @{ 'foo' = 'bar' }
            }
            Disconnect-Maester 6>$null
            InModuleScope Maester {
                $__MtSession.GitHubConnection | Should -BeNullOrEmpty
                $__MtSession.GitHubAuthHeader | Should -BeNullOrEmpty
                $__MtSession.GitHubCache.Count | Should -Be 0
            }
        }
    }

    Context 'Module-qualified invocation (Maester\Disconnect-Maester)' {
        It 'clears GitHub session state' {
            InModuleScope Maester {
                $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $true; Organization = 'myorg' }
                $__MtSession.GitHubAuthHeader = @{ Authorization = 'Bearer token' }
                $__MtSession.GitHubCache      = @{ 'foo' = 'bar' }
            }
            Maester\Disconnect-Maester 6>$null
            InModuleScope Maester {
                $__MtSession.GitHubConnection | Should -BeNullOrEmpty
                $__MtSession.GitHubAuthHeader | Should -BeNullOrEmpty
                $__MtSession.GitHubCache.Count | Should -Be 0
            }
        }
    }

    Context 'Disconnect-MtMaester alias' {
        It 'clears GitHub session state' {
            InModuleScope Maester {
                $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $true; Organization = 'myorg' }
                $__MtSession.GitHubAuthHeader = @{ Authorization = 'Bearer token' }
                $__MtSession.GitHubCache      = @{ 'foo' = 'bar' }
            }
            Disconnect-MtMaester 6>$null
            InModuleScope Maester {
                $__MtSession.GitHubConnection | Should -BeNullOrEmpty
                $__MtSession.GitHubAuthHeader | Should -BeNullOrEmpty
                $__MtSession.GitHubCache.Count | Should -Be 0
            }
        }
    }

    Context 'Disconnect-MtGraph alias' {
        It 'does not clear GitHub session state' {
            InModuleScope Maester {
                $__MtSession.Connections      = @('GitHub')
                $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $true; Organization = 'myorg' }
                $__MtSession.GitHubAuthHeader = @{ Authorization = 'Bearer token' }
                $__MtSession.GitHubCache      = @{ 'foo' = 'bar' }
            }
            Disconnect-MtGraph 6>$null
            InModuleScope Maester {
                $__MtSession.GitHubConnection | Should -Not -BeNullOrEmpty
                $__MtSession.GitHubConnection.Organization | Should -Be 'myorg'
                $__MtSession.GitHubAuthHeader | Should -Not -BeNullOrEmpty
                $__MtSession.GitHubAuthHeader['Authorization'] | Should -Be 'Bearer token'
                $__MtSession.GitHubCache['foo'] | Should -Be 'bar'
            }
        }
    }

    Context 'When no GitHub state exists' {
        It 'Produces no GitHub-related host output' {
            $hostOutput = Disconnect-Maester 6>&1 | Out-String
            $hostOutput | Should -Not -Match 'Disconnected from GitHub'
        }
    }
}

Describe 'Disconnect-Maester - Active Directory session lifecycle' {
    BeforeEach {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        Mock Disconnect-MgGraph -ModuleName Maester {}

        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.ADConnection = [PSCustomObject]@{
                Connected        = $true
                DomainController = 'dc01.contoso.com'
            }

            $__MtSession.ADCredential = [PSCredential]::new('CONTOSO\Maester', ([System.Security.SecureString]::new()))
            $__MtSession.ADCache = @{ DomainState = [PSCustomObject]@{ Domain = 'contoso.com' } }
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.ADConnection = $null
            $__MtSession.ADCredential = $null
            $__MtSession.ADCache = @{}
        }
    }

    It 'Clears Active Directory state even if another Connect-Maester call replaced the service list' {
        InModuleScope Maester {
            $__MtSession.Connections = @('Graph')
        }

        Disconnect-Maester 6>$null

        InModuleScope Maester {
            $__MtSession.ADConnection | Should -BeNullOrEmpty
            $__MtSession.ADCredential | Should -BeNullOrEmpty
            $__MtSession.ADCache.Count | Should -Be 0
        }
    }

    It 'Preserves Active Directory state when only Disconnect-MtGraph is requested' {
        Disconnect-MtGraph 6>$null

        InModuleScope Maester {
            $__MtSession.ADConnection.Connected | Should -BeTrue
            $__MtSession.ADCredential.UserName | Should -Be 'CONTOSO\Maester'
            $__MtSession.ADCache.Count | Should -Be 1
        }
    }
}

Describe 'Disconnect-Maester - Teams unified settings authentication lifecycle' {
    BeforeEach {
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.TeamsCache = @{ 'UnifiedAppSettings:tenant' = @('stale') }
            $__MtSession.TeamsUnifiedSettingsAccessToken = 'connected-token'
            $__MtSession.TeamsUnifiedSettingsTenantId = '11111111-1111-1111-1111-111111111111'
            $__MtSession.TeamsEnvironmentName = 'TeamsGCCH'
        }
    }

    It 'Clears the Teams unified settings connection state' {
        Disconnect-Maester
        InModuleScope Maester {
            $__MtSession.TeamsCache.Count | Should -Be 0
            $__MtSession.TeamsUnifiedSettingsAccessToken | Should -BeNullOrEmpty
            $__MtSession.TeamsUnifiedSettingsTenantId | Should -BeNullOrEmpty
            $__MtSession.TeamsEnvironmentName | Should -BeNullOrEmpty
        }
    }
}

Describe 'Disconnect-Maester - service disconnects' {
    BeforeAll {
        # The Exchange Online and Teams modules are optional; stand in for their commands when they are not installed.
        $script:createdStubs = @()
        $stubBodies = @{
            'Connect-MicrosoftTeams' = {
                [CmdletBinding()]
                param([string]$TeamsEnvironmentName, [switch]$UseDeviceAuthentication)
                $null = $PSBoundParameters
            }
            'Disconnect-ExchangeOnline' = {
                [CmdletBinding()]
                param([switch]$Confirm)
                $null = $PSBoundParameters
            }
        }
        foreach ($cmd in 'Disconnect-ExchangeOnline', 'Disconnect-MicrosoftTeams', 'Disconnect-AzAccount', 'Disconnect-PnPOnline',
            'Connect-MicrosoftTeams', 'Connect-ExchangeOnline', 'Get-ConnectionInformation') {
            if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
                $stubBody = if ($stubBodies.ContainsKey($cmd)) { $stubBodies[$cmd] } else { { } }
                New-Item -Path "function:global:$cmd" -Value $stubBody | Out-Null
                $script:createdStubs += $cmd
            }
        }
    }

    AfterAll {
        foreach ($cmd in $script:createdStubs) {
            Remove-Item -Path "function:global:$cmd" -ErrorAction SilentlyContinue
        }
    }

    BeforeEach {
        Mock Disconnect-MgGraph -ModuleName Maester {}
        Mock Disconnect-ExchangeOnline -ModuleName Maester {}
        Mock Disconnect-MicrosoftTeams -ModuleName Maester {}
        Mock Disconnect-AzAccount -ModuleName Maester {}
        Mock Disconnect-PnPOnline -ModuleName Maester {}
        Mock Get-Module -ModuleName Maester { $null } -ParameterFilter { $Name -eq 'ADOPS' }

        InModuleScope Maester {
            $__MtSession.Connections = @('Graph', 'ExchangeOnline', 'Teams')
        }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.Connections = @()
            $__MtSession.ExoCache = @{}
            $__MtSession.SpoCache = @{}
            $__MtSession.TeamsCache = @{}
            $__MtSession.ConnectionSummary = @()
        }
    }

    It 'forgets only GitHub when it is disconnected separately' {
        InModuleScope Maester { $__MtSession.Connections = @('GitHub', 'Graph') }
        Disconnect-MtGitHub
        InModuleScope Maester { $__MtSession.Connections | Should -Be @('Graph') }
    }

    Context 'Repeated connections in one session' {
        BeforeEach {
            InModuleScope Maester { $__MtSession.Connections = @() }
            Mock Write-MtConnectionSummary -ModuleName Maester {}
            Mock Get-MtGraphScope -ModuleName Maester { @('Directory.Read.All') }
            Mock Connect-MgGraph -ModuleName Maester {}
            Mock Get-MgContext -ModuleName Maester { [pscustomobject]@{ AuthType = 'AppOnly' } }
            Mock Connect-MicrosoftTeams -ModuleName Maester {}
            Mock Connect-ExchangeOnline -ModuleName Maester {}
            Mock Get-ConnectionInformation -ModuleName Maester {}
            Mock Connect-MtServiceRest -ModuleName Maester {
                InModuleScope Maester -Parameters @{ Names = $Service } {
                    param($Names)
                    foreach ($name in $Names) {
                        $__MtSession.ServiceTokens[$name] = @{ Service = $name }
                        [pscustomobject]@{ Name = "$name (REST)"; Status = 'Connected'; Details = '' }
                    }
                }
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.ServiceTokens = @{}
                $__MtSession.PackConnections = @{}
            }
        }

        It 'lists a REST-only Teams connection and forgets it without a module disconnect' {
            Connect-Maester -Service Teams -UseRest
            (Get-MtSession).Connections | Should -Be @('Teams')

            Disconnect-Maester -WarningAction Stop
            (Get-MtSession).Connections | Should -BeNullOrEmpty
            InModuleScope Maester { $__MtSession.ServiceTokens.Count | Should -Be 0 }
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 0 -Exactly
        }

        It 'clears REST sessions and cached reads without calling Exchange or PnP' {
            Connect-Maester -Service ExchangeOnline, SecurityCompliance, SharePointOnline -UseRest
            InModuleScope Maester { $__MtSession.SpoCache = @{ SpoTenant = 'cached' } }
            @((Get-MtSession).Connections | Sort-Object) | Should -Be @('ExchangeOnline', 'SecurityCompliance', 'SharePointOnline')

            Disconnect-Maester -WarningAction Stop
            (Get-MtSession).Connections | Should -BeNullOrEmpty
            InModuleScope Maester { $__MtSession.SpoCache.Count | Should -Be 0 }
            Should -Invoke Disconnect-ExchangeOnline -ModuleName Maester -Times 0 -Exactly
            Should -Invoke Disconnect-PnPOnline -ModuleName Maester -Times 0 -Exactly
        }

        It 'lists Teams once and closes both connections when REST is added to a module session' {
            Connect-Maester -Service Teams
            Connect-Maester -Service Teams -UseRest
            (Get-MtSession).Connections | Should -Be @('Teams')

            Disconnect-Maester -WarningAction Stop
            Disconnect-Maester -WarningAction Stop
            (Get-MtSession).Connections | Should -BeNullOrEmpty
            InModuleScope Maester { $__MtSession.ServiceTokens.Count | Should -Be 0 }
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 1 -Exactly
        }

        It 'clears the previous REST connection when a new sign-in fails' {
            Connect-Maester -Service Teams -UseRest
            (Get-MtSession).Connections | Should -Be @('Teams')
            Mock Connect-MtServiceRest -ModuleName Maester { throw 'Sign-in failed' }
            Connect-Maester -Service Teams -UseRest
            (Get-MtSession).Connections | Should -BeNullOrEmpty
            Disconnect-Maester -WarningAction Stop
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 0 -Exactly
        }

        It 'clears the Exchange cache and summary before a pack warning stops the command' {
            InModuleScope Maester {
                $__MtSession.Connections = @('Example.One')
                $__MtSession.ConnectionSummary = @([pscustomobject]@{ Service = 'Example.One' })
                $__MtSession.ExoCache = @{ OrganizationConfig = 'cached' }
                $__MtSession.PackConnections = @{ 'Example.One' = @{ Value = 'cached' } }
            }
            Mock Get-MtServiceRegistry -ModuleName Maester { @{ Services = @{ 'Example.One' = @{ Pack = @{} } } } }
            Mock Invoke-MtPackConnector -ModuleName Maester { throw 'private detail' }

            { Disconnect-Maester -WarningAction Stop } | Should -Throw '*Example.One*'
            InModuleScope Maester {
                $__MtSession.PackConnections.Count | Should -Be 0
                $__MtSession.ExoCache.Count | Should -Be 0
                $__MtSession.ConnectionSummary | Should -BeNullOrEmpty
                $__MtSession.Connections | Should -Be @('Example.One')
            }
        }

        It 'disconnects Graph once after <Case> and leaves Teams for the general disconnect' -ForEach @(
            @{ Case = 'one call'; Together = $true }
            @{ Case = 'separate calls'; Together = $false }
        ) {
            if ($Together) {
                Connect-Maester -Service Graph, Teams
            } else {
                Connect-Maester -Service Graph
                Connect-Maester -Service Teams
            }

            Disconnect-MtGraph
            Should -Invoke Disconnect-MgGraph -ModuleName Maester -Times 1 -Exactly
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 0 -Exactly
            InModuleScope Maester { $__MtSession.Connections | Should -Be @('Teams') }

            Disconnect-Maester
            Should -Invoke Disconnect-MgGraph -ModuleName Maester -Times 1 -Exactly
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 1 -Exactly
        }

        It 'keeps earlier services across a cache reset but summarizes only the latest call' {
            Connect-Maester -Service Graph, ExchangeOnline
            InModuleScope Maester { Clear-ModuleVariable }
            Connect-Maester -Service Teams
            Connect-Maester -Service teams
            InModuleScope Maester {
                $__MtSession.ConnectionSummary.Service | Should -Be 'Microsoft Teams'
                $__MtSession.Connections | Should -HaveCount 3
            }

            Disconnect-Maester
            Disconnect-Maester
            foreach ($cmd in 'Disconnect-MgGraph', 'Disconnect-ExchangeOnline', 'Disconnect-MicrosoftTeams') {
                Should -Invoke $cmd -ModuleName Maester -Times 1 -Exactly
            }
        }

        It 'does not disconnect a service whose first connection failed' {
            Mock Connect-MicrosoftTeams -ModuleName Maester { throw 'Sign-in failed' }
            Connect-Maester -Service Teams
            Disconnect-Maester
            Should -Invoke Disconnect-MicrosoftTeams -ModuleName Maester -Times 0 -Exactly
        }

        It 'retries only the failed disconnects and closes shared providers once' {
            InModuleScope Maester {
                $__MtSession.Connections = @('Graph', 'Azure', 'Dataverse', 'ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')
            }
            Mock Disconnect-MgGraph -ModuleName Maester { throw 'Busy' }
            Mock Disconnect-ExchangeOnline -ModuleName Maester { throw 'Busy' }
            Disconnect-Maester -WarningAction SilentlyContinue
            InModuleScope Maester {
                $__MtSession.Connections | Should -Be @('Graph', 'ExchangeOnline', 'SecurityCompliance')
            }

            Mock Disconnect-MgGraph -ModuleName Maester {}
            Mock Disconnect-ExchangeOnline -ModuleName Maester {}
            Disconnect-Maester
            InModuleScope Maester { $__MtSession.Connections | Should -BeNullOrEmpty }
            foreach ($cmd in 'Disconnect-AzAccount', 'Disconnect-PnPOnline', 'Disconnect-MicrosoftTeams') {
                Should -Invoke $cmd -ModuleName Maester -Times 1 -Exactly
            }
            foreach ($cmd in 'Disconnect-MgGraph', 'Disconnect-ExchangeOnline') {
                Should -Invoke $cmd -ModuleName Maester -Times 2 -Exactly
            }
        }

        It 'clears pack state and retries only the service name when a disconnect fails' {
            InModuleScope Maester {
                $__MtSession.Connections = @('Example.One', 'Example.Two')
                $__MtSession.PackConnections = @{ 'Example.One' = @{ Value = @{ Token = 'sample' } } }
            }
            Mock Get-MtServiceRegistry -ModuleName Maester {
                @{ Services = @{ 'Example.One' = @{ Pack = @{} }; 'Example.Two' = @{ Pack = @{} } } }
            }
            Mock Invoke-MtPackConnector -ModuleName Maester { if ($Service -eq 'Example.One') { throw 'private detail' } }
            try {
                Disconnect-Maester -WarningVariable disconnectWarnings -WarningAction SilentlyContinue
                InModuleScope Maester {
                    $__MtSession.PackConnections.Count | Should -Be 0
                    $__MtSession.Connections | Should -Be @('Example.One')
                }
                "$disconnectWarnings" | Should -Match 'Example\.One'
                "$disconnectWarnings" | Should -Not -Match 'private detail'
                Mock Invoke-MtPackConnector -ModuleName Maester {}
                Disconnect-Maester
                InModuleScope Maester {
                    $__MtSession.PackConnections.Count | Should -Be 0
                    $__MtSession.Connections | Should -BeNullOrEmpty
                }
                Should -Invoke Invoke-MtPackConnector -ModuleName Maester -Times 2 -Exactly -ParameterFilter { $Service -eq 'Example.One' }
                Should -Invoke Invoke-MtPackConnector -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Service -eq 'Example.Two' }
            } finally {
                InModuleScope Maester { $__MtSession.PackConnections = @{} }
            }
        }

        It 'forgets unregistered pack services with and without stored state' {
            Mock Get-MtServiceRegistry -ModuleName Maester { @{ Services = @{} } }
            Mock Invoke-MtPackConnector -ModuleName Maester { throw 'No installed pack' }
            InModuleScope Maester {
                $__MtSession.Connections = @('Example.Gone', 'Example.Retry')
                $__MtSession.PackConnections = @{ 'Example.Gone' = @{ Value = @{ Token = 'sample' } } }
            }
            try {
                Disconnect-Maester
                InModuleScope Maester {
                    $__MtSession.PackConnections.Count | Should -Be 0
                    $__MtSession.Connections | Should -BeNullOrEmpty
                }
                Should -Invoke Invoke-MtPackConnector -ModuleName Maester -Times 0 -Exactly
            } finally {
                InModuleScope Maester { $__MtSession.PackConnections = @{} }
            }
        }
    }

    It 'Disconnects from Exchange Online without asking for confirmation' {
        # Pester hands -Confirm to a mock as extra arguments ('-Confirm:', False) instead of binding it.
        $script:exchangeArguments = $null
        Mock Disconnect-ExchangeOnline -ModuleName Maester { $script:exchangeArguments = @($args) }

        Disconnect-Maester 6>$null

        Should -Invoke Disconnect-ExchangeOnline -ModuleName Maester -Times 1 -Exactly
        ($script:exchangeArguments -join ' ') | Should -Match '-Confirm:\s+False'
    }

    It 'Clears the Exchange Online cache when the service list includes Exchange Online' {
        InModuleScope Maester {
            $__MtSession.ExoCache = @{ ConnectionInformation = [pscustomobject]@{ Name = 'ExchangeOnline_1'; State = 'Connected' } }
        }

        Disconnect-Maester 6>$null

        Should -Invoke Disconnect-ExchangeOnline -ModuleName Maester -Times 1 -Exactly
        InModuleScope Maester { $__MtSession.ExoCache.Count | Should -Be 0 }
    }

    It 'Clears the Exchange Online cache when the service list does not include Exchange Online' {
        # Exchange Online was connected directly, or by an earlier Connect-Maester call that another one replaced.
        InModuleScope Maester {
            $__MtSession.Connections = @('Graph')
            $__MtSession.ExoCache = @{ ConnectionInformation = [pscustomobject]@{ Name = 'ExchangeOnline_1'; State = 'Connected' } }
        }

        Disconnect-Maester 6>$null

        Should -Invoke Disconnect-ExchangeOnline -ModuleName Maester -Times 0 -Exactly
        InModuleScope Maester { $__MtSession.ExoCache.Count | Should -Be 0 }
    }

    It 'Clears the Exchange Online cache even when Disconnect-ExchangeOnline fails' {
        Mock Disconnect-ExchangeOnline -ModuleName Maester { throw 'disconnect failed' }
        InModuleScope Maester {
            $__MtSession.ExoCache = @{ ConnectionInformation = [pscustomobject]@{ Name = 'ExchangeOnline_1'; State = 'Connected' } }
        }

        # Called directly: a script block passed to Should would keep the warning variable in its own scope.
        Disconnect-Maester -WarningVariable disconnectWarnings -WarningAction SilentlyContinue 6>$null

        "$disconnectWarnings" | Should -BeLike '*Disconnect-ExchangeOnline*disconnect failed*'
        InModuleScope Maester { $__MtSession.ExoCache.Count | Should -Be 0 }
    }

    It 'Keeps the other sessions, caches and summary under <Call> with <Services>' -ForEach @(
        @{ Call = { Disconnect-MtGraph }; Services = @('Graph', 'Azure', 'ExchangeOnline', 'SharePointOnline', 'Teams') }
        @{ Call = { Maester\Disconnect-MtGraph }; Services = @('Graph', 'Teams') }
        @{ Call = { Disconnect-MtGraph }; Services = @('Graph') }
        @{ Call = { & 'Disconnect-MtGraph' }; Services = @('Graph', 'ExchangeOnline') }
    ) {
        InModuleScope Maester -Parameters @{ Services = $Services } {
            param($Services)
            $__MtSession.Connections = $Services
            $__MtSession.ConnectionSummary = @(
                [pscustomobject]@{ Service = 'Microsoft Graph' }
                [pscustomobject]@{ Service = 'Exchange Online' }
                [pscustomobject]@{ Service = 'Microsoft Teams' }
            )
            $__MtSession.ExoCache = @{ ConnectionInformation = [pscustomobject]@{ State = 'Connected' } }
            $__MtSession.SpoCache = @{ Tenant = 'cached' }
            $__MtSession.TeamsCache = @{ Policy = 'cached' }
        }

        & $Call

        Should -Invoke Disconnect-MgGraph -ModuleName Maester -Times 1 -Exactly
        foreach ($other in 'Disconnect-AzAccount', 'Disconnect-ExchangeOnline', 'Disconnect-PnPOnline', 'Disconnect-MicrosoftTeams') {
            Should -Invoke $other -ModuleName Maester -Times 0 -Exactly
        }
        InModuleScope Maester {
            $__MtSession.ConnectionSummary.Service | Should -Be @('Exchange Online', 'Microsoft Teams')
            $__MtSession.ExoCache.ConnectionInformation.State | Should -Be 'Connected'
            $__MtSession.SpoCache.Tenant | Should -Be 'cached'
            $__MtSession.TeamsCache.Policy | Should -Be 'cached'
        }
    }

    It 'Disconnects all services through <Command> after a Graph-only disconnect' -ForEach @(
        @{ Command = 'Disconnect-Maester' }
        @{ Command = 'Disconnect-MtMaester' }
    ) {
        InModuleScope Maester {
            $__MtSession.Connections = @('Graph', 'Azure', 'ExchangeOnline', 'SharePointOnline', 'Teams')
            $__MtSession.ConnectionSummary = @([pscustomobject]@{ Service = 'Exchange Online' })
            $__MtSession.ExoCache = @{ ConnectionInformation = 'cached' }
        }

        Disconnect-MtGraph
        & $Command
        Should -Invoke Disconnect-MgGraph -ModuleName Maester -Times 1 -Exactly

        foreach ($other in 'Disconnect-AzAccount', 'Disconnect-ExchangeOnline', 'Disconnect-PnPOnline', 'Disconnect-MicrosoftTeams') {
            Should -Invoke $other -ModuleName Maester -Times 1 -Exactly
        }
        InModuleScope Maester {
            $__MtSession.ConnectionSummary | Should -BeNullOrEmpty
            $__MtSession.ExoCache.Count | Should -Be 0
        }
    }

    It 'Still disconnects the other services when <Failing> fails' -ForEach @(
        @{ Failing = 'Microsoft Graph'; Command = 'Disconnect-MgGraph' }
        @{ Failing = 'Exchange Online'; Command = 'Disconnect-ExchangeOnline' }
        @{ Failing = 'Microsoft Teams'; Command = 'Disconnect-MicrosoftTeams' }
    ) {
        Mock $Command -ModuleName Maester { throw 'disconnect failed' }

        # Called directly: a script block passed to Should would keep the warning variable in its own scope.
        Disconnect-Maester -WarningVariable disconnectWarnings -WarningAction SilentlyContinue 6>$null

        "$disconnectWarnings" | Should -BeLike "*$Command*disconnect failed*"

        foreach ($other in 'Disconnect-MgGraph', 'Disconnect-ExchangeOnline', 'Disconnect-MicrosoftTeams') {
            Should -Invoke $other -ModuleName Maester -Times 1 -Exactly
        }
    }
}
