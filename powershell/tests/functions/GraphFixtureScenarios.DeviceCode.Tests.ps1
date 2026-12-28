# Change only the policy or the declared emergency accounts in a private copy of the passing scenario.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/device-code-block'
    $script:Ids = 'CISA.MS.AAD.3.9', 'CIS.M365.5.2.2.12'
}

Describe 'Device code flow policies' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It '<Case> gives <Cisa> for CISA and <Cis> for CIS' -ForEach @(
        @{ Case = 'all'; Cisa = 'Passed'; Cis = 'Passed' }
        @{ Case = 'user'; Cisa = 'Failed'; Cis = 'Passed'; User = $true }
        @{ Case = 'group'; Cisa = 'Failed'; Cis = 'Passed'; Group = $true }
        @{ Case = 'application'; Cisa = 'Failed'; Cis = 'Investigate' }
        @{ Case = 'guests'; Cisa = 'Failed'; Cis = 'Passed' }
        @{ Case = 'role'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'sync-role'; Cisa = 'Failed'; Cis = 'Passed' }
        @{ Case = 'report-only'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'disabled'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'no-condition'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'no-policy'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'two-policies'; Cisa = 'Passed'; Cis = 'Passed' }
        @{ Case = 'two-methods'; Cisa = 'Passed'; Cis = 'Passed' }
        @{ Case = 'forbidden'; Cisa = 'Skipped'; Cis = 'Error'; Status = 403 }
        @{ Case = 'declared-user'; Cisa = 'Passed'; Cis = 'Passed'; User = $true; DeclareUser = $true }
        @{ Case = 'declared-group'; Cisa = 'Passed'; Cis = 'Passed'; Group = $true; DeclareGroup = $true }
        @{ Case = 'both-declared'; Cisa = 'Passed'; Cis = 'Passed'; User = $true; Group = $true; DeclareUser = $true; DeclareGroup = $true }
        @{ Case = 'only-user-declared'; Cisa = 'Failed'; Cis = 'Passed'; User = $true; Group = $true; DeclareUser = $true }
        @{ Case = 'missing-user'; Cisa = 'Error'; Cis = 'Passed'; User = $true; DeclareUser = $true; Missing = $true }
        @{ Case = 'unauthorized'; Cisa = 'Skipped'; Cis = 'Error'; Status = 401 }
        @{ Case = 'unavailable'; Cisa = 'Error'; Cis = 'Error'; Status = 503 }
        @{ Case = 'methods-as-array'; Cisa = 'Passed'; Cis = 'Passed' }
        @{ Case = 'one-user'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'one-application'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'excluded-location'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'device-filter'; Cisa = 'Failed'; Cis = 'Failed' }
        @{ Case = 'no-block'; Cisa = 'Failed'; Cis = 'Failed' }
    ) {
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath $script:Source -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $file = Get-ChildItem -Path "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json"
        $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        $body = $data.response.body
        $policy = $body.value[0]
        $conditions = $policy.conditions
        $userId = 'fa4efa4e-0000-4000-8000-000000003902'
        $groupId = 'fa4efa4e-0000-4000-8000-000000003903'
        $appId = 'fa4efa4e-0000-4000-8000-000000003904'

        if ($User) { $conditions.users.excludeUsers = @($userId) }
        if ($Group) { $conditions.users.excludeGroups = @($groupId) }
        switch ($Case) {
            'application' { $conditions.applications.excludeApplications = @($appId) }
            'guests' { $conditions.users.excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = @{ membershipKind = 'all' } } }
            'role' { $conditions.users.excludeRoles = @('fa4efa4e-0000-4000-8000-000000003905') }
            'sync-role' { $conditions.users.excludeRoles = @('d29b2b05-8046-44ba-8758-1e26182fcf32') }
            'report-only' { $policy.state = 'enabledForReportingButNotEnforced' }
            'disabled' { $policy.state = 'disabled' }
            'no-condition' { $conditions.authenticationFlows = $null }
            'no-policy' { $body.value = @() }
            'two-policies' {
                $full = $policy | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
                $full.id = 'fa4efa4e-0000-4000-8000-000000003906'
                $full.displayName = 'Second policy'
                $conditions.users.excludeGroups = @($groupId)
                $body.value += $full
            }
            'two-methods' { $conditions.authenticationFlows.transferMethods = 'deviceCodeFlow,authenticationTransfer' }
            'methods-as-array' { $conditions.authenticationFlows.transferMethods = @('authenticationTransfer', 'deviceCodeFlow') }
            'one-user' { $conditions.users.includeUsers = @($userId) }
            'one-application' { $conditions.applications.includeApplications = @($appId) }
            'excluded-location' { $conditions.locations = @{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } }
            'device-filter' { $conditions.devices = @{ deviceFilter = @{ mode = 'exclude'; rule = 'device.isCompliant -eq True' } } }
            'no-block' { $policy.grantControls.builtInControls = @('mfa') }
        }
        if ($Status) {
            $null = New-MtGraphFixture @fixture -Uri $data.request.uri -StatusCode $Status -Response @{ error = @{ code = 'TestError'; message = "HTTP $Status" } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $data.request.uri -Response $body
        }

        $accounts = @()
        if ($DeclareUser) {
            $accounts += @{ Id = $userId; Type = 'User' }
            $uri = "v1.0/users/$userId" + '?$select=id,displayName'
            if ($Missing) {
                $null = New-MtGraphFixture @fixture -Uri $uri -StatusCode 404 -Response @{ error = @{ code = 'Request_ResourceNotFound'; message = 'User not found.' } }
            } else {
                $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ id = $userId; displayName = 'Emergency user' }
            }
        }
        if ($DeclareGroup) {
            $accounts += @{ Id = $groupId; Type = 'Group' }
            $uri = "v1.0/groups/$groupId" + '?$select=id,displayName'
            $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ id = $groupId; displayName = 'Emergency group' }
        }

        $config = @{ GlobalSettings = @{ EmergencyAccessAccounts = $accounts } }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $rows = @(Invoke-MtTest -Id $script:Ids -Config $config -WarningAction SilentlyContinue)
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        ($rows | Where-Object Id -eq 'CIS.M365.5.2.2.12').Result | Should -Be $Cis
        $row = $rows | Where-Object Id -eq 'CISA.MS.AAD.3.9'
        $row.Result | Should -Be $Cisa
        if ($Cisa -eq 'Passed') {
            $row.ResultDetail.TestResult | Should -Not -Match 'Remove scope limits and unapproved exclusions'
        } elseif ($Case -eq 'excluded-location') {
            $row.ResultDetail.TestResult | Should -Match 'Remove scope limits and unapproved exclusions'
        }
        if ($Case -eq 'excluded-location') { $row.ResultDetail.TestResult | Should -Match 'locations are limited' }
        if ($Case -eq 'device-filter') { $row.ResultDetail.TestResult | Should -Match 'device filter' }
        if ($Case -in 'user', 'group', 'only-user-declared') {
            $row.ResultDetail.TestResult | Should -Match 'Block device code'
            $row.ResultDetail.TestResult | Should -Match $(if ($Group) { $groupId } else { $userId })
            $row.ResultDetail.TestResult | Should -Match 'EmergencyAccessAccounts'
        }
    }
}
