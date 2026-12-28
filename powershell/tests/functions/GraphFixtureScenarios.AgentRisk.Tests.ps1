# Exercise both checks against the same Conditional Access snapshot, with no live Graph calls.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/agent-risk-all'
    $script:Ids = 'CISA.MS.AAD.9.1', 'MT.1181'
}

Describe 'Blocking high-risk agent identities' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It '<Case> gives <Cisa> for CISA.MS.AAD.9.1 and <Maester> for MT.1181' -ForEach @(
        @{ Case = 'all-resources'; Cisa = 'Passed'; Maester = 'Passed' }
        @{ Case = 'agent-resources'; Cisa = 'Passed'; Maester = 'Failed' }
        @{ Case = 'agent-resources-as-string'; Cisa = 'Passed'; Maester = 'Failed' }
        @{ Case = 'comma-separated-risks'; Cisa = 'Passed'; Maester = 'Passed' }
        @{ Case = 'medium-risk-only'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'no-high-risk-condition'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'client-types-restricted'; Cisa = 'Failed'; Maester = 'Passed' }
        @{ Case = 'one-agent'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'agent-exclusion'; Cisa = 'Failed'; Maester = 'Failed'; ShowName = $true }
        @{ Case = 'agent-filter'; Cisa = 'Failed'; Maester = 'Failed'; ShowName = $true }
        @{ Case = 'resource-exclusion'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'resource-filter'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'no-block'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'report-only'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'disabled'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'empty'; Cisa = 'Failed'; Maester = 'Failed' }
        @{ Case = 'narrow-then-full'; Cisa = 'Passed'; Maester = 'Passed' }
        @{ Case = 'policies-denied'; Cisa = 'Skipped'; Maester = 'Error'; Status = 403 }
        @{ Case = 'policies-unavailable'; Cisa = 'Error'; Maester = 'Error'; Status = 503 }
        @{ Case = 'plans-denied'; Cisa = 'Passed'; Maester = 'Passed'; Status = 403 }
        @{ Case = 'malformed-plan'; Cisa = 'Error'; Maester = 'Error' }
    ) {
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath $script:Source -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $file = Get-ChildItem -Path "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json"
        $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        $body = $data.response.body
        $uri = $data.request.uri
        $policy = $body.value[0]
        $conditions = $policy.conditions
        $agents = $conditions.clientApplications
        $resources = $conditions.applications
        $id = 'fa4efa4e-0000-4000-8000-000000009102'
        $filter = @{ mode = 'include'; rule = 'CustomSecurityAttribute.Team -eq "Pilot"' }

        switch ($Case) {
            'agent-resources' { $resources.includeApplications = @('AllAgentIdResources') }
            'agent-resources-as-string' { $resources.includeApplications = 'AllAgentIdResources' }
            'comma-separated-risks' { $conditions.agentIdRiskLevels = 'medium, high' }
            'medium-risk-only' { $conditions.agentIdRiskLevels = @('medium') }
            'no-high-risk-condition' { $conditions.Remove('agentIdRiskLevels') }
            'client-types-restricted' { $conditions.clientAppTypes = @('browser') }
            'one-agent' { $agents.includeAgentIdServicePrincipals = @($id) }
            'agent-exclusion' { $agents.excludeAgentIdServicePrincipals = @($id) }
            'agent-filter' { $agents.agentIdServicePrincipalFilter = $filter }
            'resource-exclusion' { $resources.excludeApplications = @($id) }
            'resource-filter' { $resources.applicationFilter = $filter }
            'no-block' { $policy.grantControls.builtInControls = @('mfa') }
            'report-only' { $policy.state = 'enabledForReportingButNotEnforced' }
            'disabled' { $policy.state = 'disabled' }
            'empty' { $body.value = @() }
            'narrow-then-full' {
                $full = $policy | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
                $full.id = 'fa4efa4e-0000-4000-8000-000000009103'
                $full.displayName = 'Full coverage'
                $agents.excludeAgentIdServicePrincipals = @($id)
                $body.value += $full
            }
            'plans-denied' { $uri = 'beta/identity/conditionalAccess/plans' }
            'malformed-plan' {
                $uri = 'beta/identity/conditionalAccess/plans'
                $body = @{ value = @(@{ displayName = 'Plan without an ID' }) }
            }
        }

        if ($Status) {
            $null = New-MtGraphFixture @fixture -Uri $uri -StatusCode $Status -Response @{ error = @{ code = 'TestError'; message = "HTTP $Status" } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $uri -Response $body
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $rows = @(Invoke-MtTest -Id $script:Ids -Config @{} -WarningAction SilentlyContinue)
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        ($rows | Where-Object Id -eq 'MT.1181').Result | Should -Be $Maester
        $row = $rows | Where-Object Id -eq 'CISA.MS.AAD.9.1'
        $row.Result | Should -Be $Cisa
        if ($ShowName) { $row.ResultDetail.TestResult | Should -Match 'Block risky agents' }
    }
}
