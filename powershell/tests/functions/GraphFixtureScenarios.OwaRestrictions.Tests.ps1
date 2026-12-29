# Graph-only replay skips tests that require Exchange. Pair a private replay with a mocked Exchange service.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/managed-device-or-strength'
    $script:Config = [pscustomobject]@{ Environment = [pscustomobject]@{ Services = [pscustomobject]@{ ExchangeOnline = $true } } }
}

Describe 'MT.1322 Outlook on the web restrictions on unmanaged devices' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'documents the check with a description, an example and its test page' {
        $path = Join-Path $PSScriptRoot '../../../tests/maester/exchange/Test.MT.1322.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $function = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
        $help = $function.GetHelpContent()
        $help.Description | Should -Not -BeNullOrEmpty
        $help.Examples -join ' ' | Should -Match '\bMT\.1322\b'
        $help.Links -join ' ' | Should -Match 'https://maester\.dev/docs/tests/MT\.1322\b'
    }

    It '<Case> returns <Expected>' -ForEach @(
        @{ Case = 'office365-read-only'; Expected = 'Passed' }
        @{ Case = 'office365-off'; Setting = 'Off'; Expected = 'Failed' }
        @{ Case = 'exchange-browser'; Setting = 'ReadOnlyPlusAttachmentsBlocked'; Expected = 'Passed' }
        @{ Case = 'all-resources'; Expected = 'Passed' }
        @{ Case = 'no-ca'; Expected = 'Failed' }
        @{ Case = 'neither'; Setting = 'Off'; Expected = 'Skipped' }
        @{ Case = 'disabled'; Expected = 'Failed' }
        @{ Case = 'report-only'; Expected = 'Failed' }
        @{ Case = 'report-only-off'; Setting = 'Off'; Expected = 'Skipped' }
        @{ Case = 'session-off'; Expected = 'Failed' }
        @{ Case = 'unrelated-app'; Expected = 'Failed' }
        @{ Case = 'exchange-excluded'; Expected = 'Failed' }
        @{ Case = 'suite-excluded'; Setting = 'Off'; Expected = 'Skipped' }
        @{ Case = 'no-browser'; Expected = 'Failed' }
        @{ Case = 'one-group'; Expected = 'Passed' }
        @{ Case = 'one-group-off'; Setting = 'Off'; Expected = 'Failed' }
        @{ Case = 'excluded-user'; Expected = 'Passed' }
        @{ Case = 'excluded-location'; Expected = 'Passed' }
        @{ Case = 'device-filter'; Expected = 'Passed' }
        @{ Case = 'risk'; Expected = 'Passed' }
        @{ Case = 'narrow-and-full'; Expected = 'Passed' }
        @{ Case = 'compliant'; Grant = 'compliantDevice'; Setting = 'Off'; Expected = 'Passed' }
        @{ Case = 'hybrid'; Grant = 'domainJoinedDevice'; Expected = 'Passed' }
        @{ Case = 'either-device'; Grant = 'compliantDevice', 'domainJoinedDevice'; Expected = 'Passed' }
        @{ Case = 'and-mfa'; Grant = 'compliantDevice', 'mfa'; Expected = 'Passed' }
        @{ Case = 'or-mfa'; Grant = 'compliantDevice', 'mfa'; Expected = 'Failed' }
        @{ Case = 'scoped-grant'; Grant = 'compliantDevice'; Expected = 'Investigate' }
        @{ Case = 'custom-off'; Custom = 'Off'; Expected = 'Investigate' }
        @{ Case = 'custom-strict'; Custom = 'ReadOnlyPlusAttachmentsBlocked'; Expected = 'Passed' }
        @{ Case = 'custom-unknown'; Custom = 'FutureValue'; Expected = 'Investigate' }
        @{ Case = 'no-default'; Expected = 'Investigate' }
        @{ Case = 'two-defaults'; Custom = 'ReadOnly'; Expected = 'Investigate' }
        @{ Case = 'unknown'; Setting = 'FutureValue'; Expected = 'Investigate' }
        @{ Case = 'missing-value'; Expected = 'Investigate' }
        @{ Case = 'graph-denied'; Expected = 'Skipped' }
        @{ Case = 'exchange-denied'; Expected = 'Skipped' }
        @{ Case = 'application-filter'; Expected = 'Investigate' }
        @{ Case = 'missing-user-scope'; Expected = 'Investigate' }
        @{ Case = 'service-principal'; Expected = 'Failed' }
        @{ Case = 'registration-only'; Expected = 'Failed' }
        @{ Case = 'grant-and-session'; Grant = 'compliantDevice'; Setting = 'Off'; Expected = 'Passed' }
        @{ Case = 'or-strength'; Grant = 'compliantDevice'; Expected = 'Failed' }
        @{ Case = 'grant-platform'; Grant = 'domainJoinedDevice'; Expected = 'Failed' }
        @{ Case = 'grant-excluded-guest'; Grant = 'domainJoinedDevice'; Expected = 'Investigate' }
        @{ Case = 'exchange-server-error'; Expected = 'Error' }
        @{ Case = 'unrelated-app-exclusion'; Expected = 'Passed' }
        @{ Case = 'plans-denied'; Expected = 'Passed' }
        @{ Case = 'grant-plans-denied'; Grant = 'compliantDevice'; Setting = 'Off'; Expected = 'Passed' }
        @{ Case = 'off-plans-denied'; Setting = 'Off'; Expected = 'Investigate' }
        @{ Case = 'grant-no-default'; Grant = 'compliantDevice'; Expected = 'Passed' }
        @{ Case = 'empty-exchange'; Expected = 'Investigate' }
        @{ Case = 'empty-exchange-compliant'; Grant = 'compliantDevice'; Expected = 'Passed' }
        @{ Case = 'pilot-off'; Setting = 'Off'; Custom = 'ReadOnly'; Expected = 'Investigate' }
        @{ Case = 'all-off'; Setting = 'Off'; Custom = 'ReadOnly'; Expected = 'Failed' }
        @{ Case = 'narrow-and-full-off'; Setting = 'Off'; Custom = 'ReadOnlyPlusAttachmentsBlocked'; Expected = 'Failed' }
        @{ Case = 'excluded-grant-off'; Setting = 'Off'; Expected = 'Investigate' }
        @{ Case = 'grant-with-two-limits'; Grant = 'compliantDevice'; Expected = 'Failed' }
        @{ Case = 'excluded-grant-strict'; Expected = 'Passed' }
    ) {
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $Case) -Recurse
        $exchange = '00000002-0000-0ff1-ce00-000000000000'
        $id = 'fa4efa4e-0000-4000-8000-000000132201'
        $conditions = @{
            users = @{ includeUsers = @('All'); excludeUsers = @(); excludeGroups = @(); excludeRoles = @() }
            applications = @{ includeApplications = @('Office365'); excludeApplications = @() }
            clientAppTypes = @('all')
        }
        $policy = @{
            id = 'fa4efa4e-0000-4000-8000-000000132202'; displayName = 'Restrict downloads'; state = 'enabled'
            conditions = $conditions
            sessionControls = @{ applicationEnforcedRestrictions = @{ isEnabled = $true } }
        }
        if ($Grant) {
            $policy.sessionControls = $null
            $policy.grantControls = @{ operator = 'OR'; builtInControls = @($Grant) }
        }
        $body = @{ value = @($policy) }
        $apps = $conditions.applications
        switch ($Case) {
            'exchange-browser' { $apps.includeApplications = @($exchange); $conditions.clientAppTypes = @('browser') }
            'all-resources' { $apps.includeApplications = @('All') }
            { $_ -in 'no-ca', 'neither' } { $body.value = @() }
            'disabled' { $policy.state = 'disabled' }
            { $_ -in 'report-only', 'report-only-off' } { $policy.state = 'enabledForReportingButNotEnforced' }
            'session-off' { $policy.sessionControls.applicationEnforcedRestrictions.isEnabled = $false }
            'unrelated-app' { $apps.includeApplications = @($id) }
            'exchange-excluded' { $apps.excludeApplications = @($exchange) }
            'suite-excluded' { $apps.includeApplications = @('All'); $apps.excludeApplications = @('Office365') }
            'no-browser' { $conditions.clientAppTypes = @('mobileAppsAndDesktopClients') }
            { $_ -in 'one-group', 'one-group-off', 'pilot-off' } { $conditions.users = @{ includeUsers = @(); includeGroups = @($id) } }
            { $_ -in 'excluded-user', 'scoped-grant' } { $conditions.users.excludeUsers = @($id) }
            'excluded-location' { $conditions.locations = @{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } }
            'device-filter' { $conditions.devices = @{ deviceFilter = @{ mode = 'include'; rule = 'device.operatingSystem -eq "Windows"' } } }
            'risk' { $conditions.signInRiskLevels = @('high') }
            { $_ -in 'narrow-and-full', 'narrow-and-full-off' } {
                $full = $policy | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
                $full.id = $id
                $full.displayName = 'All users'
                $conditions.users.excludeGroups = @('fa4efa4e-0000-4000-8000-000000132203')
                $body.value += $full
            }
            'application-filter' { $apps.applicationFilter = @{ mode = 'exclude'; rule = 'CustomSecurityAttribute.Test -eq "Pilot"' } }
            'missing-user-scope' { $conditions.users = $null }
            'service-principal' { $conditions.users = $null; $conditions.clientApplications = @{ includeServicePrincipals = @('ServicePrincipalsInMyTenant') } }
            'registration-only' { $apps.includeApplications = @(); $apps.includeUserActions = @('urn:user:registersecurityinfo') }
            'grant-and-session' { $policy.sessionControls = @{ applicationEnforcedRestrictions = @{ isEnabled = $true } } }
            'or-strength' { $policy.grantControls.authenticationStrength = @{ id = $id } }
            { $_ -in 'excluded-grant-off', 'excluded-grant-strict' } {
                $body.value += @{
                    id = $id; displayName = 'Managed devices'; state = 'enabled'
                    conditions = @{
                        users = @{ includeUsers = @('All'); excludeUsers = @('fa4efa4e-0000-4000-8000-000000132203') }
                        applications = $apps; clientAppTypes = @('all')
                    }
                    grantControls = @{ operator = 'OR'; builtInControls = @('compliantDevice') }
                }
            }
            'grant-with-two-limits' {
                $conditions.users.excludeUsers = @($id)
                $conditions.platforms = @{ includePlatforms = @('windows') }
            }
            'grant-platform' { $conditions.platforms = @{ includePlatforms = @('windows') } }
            'grant-excluded-guest' { $conditions.users.excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest' } }
            'unrelated-app-exclusion' { $apps.excludeApplications = @($id) }
            'and-mfa' { $policy.grantControls.operator = 'AND' }
        }
        $null = New-MtGraphFixture @fixture -Uri 'beta/identity/conditionalAccess/policies' -Response $body
        if ($Case -eq 'graph-denied' -or $Case -like '*plans-denied') {
            $endpoint = if ($Case -like '*plans-denied') { 'plans' } else { 'policies' }
            $null = New-MtGraphFixture @fixture -Uri "beta/identity/conditionalAccess/$endpoint" -StatusCode 403 -Response @{
                error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' }
            }
        }

        $default = @{ Name = 'Renamed default'; IsDefault = $Case -notlike '*no-default'; ConditionalAccessPolicy = 'ReadOnly' }
        if ($Setting) { $default.ConditionalAccessPolicy = $Setting }
        if ($Case -eq 'missing-value') { $default.Remove('ConditionalAccessPolicy') }
        $script:owaPolicies = @(
            if ($Custom) {
                [pscustomobject]@{ Name = '[Pilot](https://example.com)'; IsDefault = $Case -eq 'two-defaults'; ConditionalAccessPolicy = $Custom }
            }
            [pscustomobject]$default
        )
        Mock Get-MtExo -ModuleName Maester {
            if ($Request -ne 'OwaMailboxPolicy') { throw "Unexpected Exchange request $Request" }
            if ($Case -eq 'exchange-server-error') { throw 'Exchange service unavailable (503)' }
            if ($Case -eq 'exchange-denied') { throw [System.UnauthorizedAccessException]::new('Access denied') }
            if ($Case -like 'empty-exchange*') { return @() }
            $script:owaPolicies
        }

        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $row = Invoke-MtTest -Id MT.1322 -Config $script:Config -WarningAction SilentlyContinue
        $row.Result | Should -Be $Expected -Because $Case
        if ($Expected -eq 'Passed') { $row.ResultDetail.TestResult.TrimStart() | Should -Match '^Well done\.' }
        if ($Case -eq 'office365-off') {
            (Invoke-MtTest -Id MT.1019 -Config $script:Config).Result | Should -Be 'Passed'
            Should -Invoke Get-MtExo -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Request -eq 'OwaMailboxPolicy' }
        }
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        if ($Case -in 'neither', 'report-only-off', 'suite-excluded') { $row.ResultDetail.TestSkipped | Should -Be 'NotApplicable' }
        if ($Grant -and $Expected -eq 'Passed') { $row.ResultDetail.TestResult | Should -Match 'device' }
        if ($Case -in 'one-group', 'one-group-off', 'excluded-user', 'excluded-location', 'device-filter', 'risk', 'narrow-and-full', 'scoped-grant') {
            $row.ResultDetail.TestResult | Should -Match 'limited scope'
        }
        if ($Case -like '*plans-denied') { $row.ResultDetail.TestResult | Should -Match 'plans could not be read' }
        if ($Case -eq 'grant-no-default') { $row.ResultDetail.TestResult | Should -Match 'default' }
        if ($Case -in 'excluded-grant-off', 'scoped-grant', 'grant-excluded-guest') {
            $row.ResultDetail.TestResult | Should -Match 'user exclusions'
        }
        if ($Case -in 'custom-off', 'pilot-off') {
            $row.ResultDetail.TestResult | Should -Match 'Pilot'
            $row.ResultDetail.TestResult | Should -Not -Match '\[Pilot\]\(https://example.com\)'
            $row.ResultDetail.TestResult | Should -Match 'assign|mailbox'
        }
    }
}
