BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'Continuous access evaluation in enabled Conditional Access policies' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
    }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'replays <Scenario> as <Expected>' -ForEach @(
        @{ Scenario = 'cae-enabled'; Expected = 'Passed'; Detail = '^Well done\.' }
        @{ Scenario = 'cae-disabled'; Expected = 'Failed'; Detail = '\[Disable CAE\]\(\S+/policyId/fa4efa4e-0000-4000-8000-000000009876\)' }
    ) {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario $Scenario
        $result = Invoke-MtTest -Id MT.9876 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        $result.ResultDetail.TestResult.TrimStart() | Should -Match $Detail
    }

    It 'returns <Expected> for <Case>' -ForEach @(
        @{ Case = 'no-policies'; Expected = 'Passed' }
        @{ Case = 'policy-off'; Expected = 'Passed' }
        @{ Case = 'report-only'; Expected = 'Passed' }
        @{ Case = 'session-null'; Expected = 'Passed' }
        @{ Case = 'other-session-control'; Expected = 'Passed' }
        @{ Case = 'strictEnforcement'; Expected = 'Passed' }
        @{ Case = 'strictLocation'; Expected = 'Passed'; Detail = 'strictLocation' }
        @{ Case = 'unknownFutureValue'; Expected = 'Investigate'; Detail = 'recognized mode' }
        @{ Case = 'user-exclusion'; Expected = 'Failed'; Detail = 'Disable CAE' }
        @{ Case = 'group-exclusion'; Expected = 'Failed' }
        @{ Case = 'role-exclusion'; Expected = 'Failed' }
        @{ Case = 'user'; Expected = 'Investigate'; Detail = 'intentional' }
        @{ Case = 'group'; Expected = 'Investigate'; Detail = 'intentional' }
        @{ Case = 'role'; Expected = 'Investigate'; Detail = 'intentional' }
        @{ Case = 'guests'; Expected = 'Investigate'; Detail = 'intentional' }
        @{ Case = 'one-resource'; Expected = 'Investigate'; Detail = 'all resources' }
        @{ Case = 'excluded-resource'; Expected = 'Investigate' }
        @{ Case = 'resource-filter'; Expected = 'Investigate' }
        @{ Case = 'device'; Expected = 'Investigate' }
        @{ Case = 'client'; Expected = 'Investigate' }
        @{ Case = 'platform'; Expected = 'Investigate' }
        @{ Case = 'location'; Expected = 'Investigate' }
        @{ Case = 'risk'; Expected = 'Investigate'; Detail = 'no conditions' }
        @{ Case = 'legacy-device-state'; Expected = 'Investigate' }
        @{ Case = 'no-flow'; Expected = 'Failed' }
        @{ Case = 'flow'; Expected = 'Investigate' }
        @{ Case = 'plan'; Expected = 'Failed'; Detail = 'Migration.+/planId/fa4efa4e-0000-4000-8000-000000009875' }
        @{ Case = 'plans-denied'; Expected = 'Investigate'; Detail = 'could not read' }
        @{ Case = 'disabled-and-plans-denied'; Expected = 'Failed'; Detail = 'could not read' }
        @{ Case = 'strict-and-disabled'; Expected = 'Failed'; Detail = 'strictLocation' }
        @{ Case = 'targeted-and-broad'; Expected = 'Failed'; Detail = 'intentional' }
        @{ Case = 'escaped-name'; Expected = 'Failed'; Detail = [regex]::Escape('Legacy \[pilot\] \| CAE') }
        @{ Case = 'policies-denied'; Expected = 'Skipped'; Reason = 'NotAuthorized' }
        @{ Case = 'server-error'; Expected = 'Error' }
    ) {
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath "$script:fixtures/cae-disabled" -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $call = Get-Content "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json" -Raw | ConvertFrom-Json -AsHashtable
        $body = $call.response.body
        $policy = $body.value[0]
        $conditions = $policy.conditions
        $apps = $conditions.applications
        $id = 'fa4efa4e-0000-4000-8000-000000009875'
        $plans = 'beta/identity/conditionalAccess/plans'
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }

        switch ($Case) {
            'no-policies' { $body.value = @() }
            'policy-off' { $policy.state = 'disabled' }
            'report-only' { $policy.state = 'enabledForReportingButNotEnforced' }
            'session-null' { $policy.sessionControls = $null }
            'other-session-control' { $policy.sessionControls = @{ signInFrequency = @{ isEnabled = $true; value = 2; type = 'hours' } } }
            { $_ -in 'strictEnforcement', 'strictLocation', 'unknownFutureValue' } { $policy.sessionControls.continuousAccessEvaluation.mode = $Case }
            'user-exclusion' { $conditions.users.excludeUsers = @($id) }
            'group-exclusion' { $conditions.users.excludeGroups = @($id) }
            'role-exclusion' { $conditions.users.excludeRoles = @($id) }
            'user' { $conditions.users = @{ includeUsers = @($id) } }
            'group' { $conditions.users = @{ includeGroups = @($id) } }
            'role' { $conditions.users = @{ includeRoles = @($id) } }
            'guests' { $conditions.users = @{ includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest' } } }
            'one-resource' { $apps.includeApplications = @($id) }
            'excluded-resource' { $apps.excludeApplications = @($id) }
            'resource-filter' { $apps.applicationFilter = @{ mode = 'exclude'; rule = 'CustomSecurityAttribute.Environment -eq "Test"' } }
            'device' { $conditions.devices = @{ deviceFilter = @{ mode = 'include'; rule = 'device.isCompliant -eq True' } } }
            'client' { $conditions.clientAppTypes = @('browser') }
            'platform' { $conditions.platforms = @{ includePlatforms = @('iOS') } }
            'location' { $conditions.locations = @{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } }
            'risk' { $conditions.signInRiskLevels = @('high') }
            'legacy-device-state' { $conditions.deviceStates = @{ includeStates = @('All'); excludeStates = @('Compliant') } }
            'no-flow' { $conditions.authenticationFlows = @{ transferMethods = 'none' } }
            'flow' { $conditions.authenticationFlows = @{ transferMethods = 'deviceCodeFlow' } }
            'plan' {
                $body.value = @()
                $plan = @{ id = $id; displayName = 'Migration'; sharedConditions = @{ users = $conditions.users } }
                $rule = @{
                    id = $policy.id; displayName = $policy.displayName; state = 'enabled'
                    conditions = @{ applications = $apps; clientAppTypes = @('all') }
                    controls = @{ sessionControls = $policy.sessionControls }
                }
                $null = New-MtGraphFixture @fixture -Uri $plans -Response @{ value = @($plan) }
                $null = New-MtGraphFixture @fixture -Uri "$plans/$id/rules" -Response @{ value = @($rule) }
            }
            { $_ -in 'plans-denied', 'disabled-and-plans-denied' } {
                if ($Case -eq 'plans-denied') { $body.value = @() }
                $null = New-MtGraphFixture @fixture -Uri $plans @denied
            }
            { $_ -in 'strict-and-disabled', 'targeted-and-broad' } {
                $other = $policy | ConvertTo-Json -Depth 12 | ConvertFrom-Json -AsHashtable
                $other.id = $id
                $other.displayName = 'Second policy'
                if ($Case -eq 'strict-and-disabled') {
                    $other.sessionControls.continuousAccessEvaluation.mode = 'strictLocation'
                } else {
                    $other.conditions.users = @{ includeGroups = @($id) }
                }
                $body.value += $other
            }
            'escaped-name' { $policy.displayName = 'Legacy [pilot] | CAE' }
        }
        if ($Case -eq 'policies-denied') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri @denied
        } elseif ($Case -eq 'server-error') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -StatusCode 500 -Response @{ error = @{ code = 'InternalServerError'; message = 'Server error.' } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -Response $body
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $result = Invoke-MtTest -Id MT.9876 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        if ($Detail) { $result.ResultDetail.TestResult | Should -Match $Detail }
        if ($Reason) { $result.ResultDetail.TestSkipped | Should -Be $Reason }
    }
}
