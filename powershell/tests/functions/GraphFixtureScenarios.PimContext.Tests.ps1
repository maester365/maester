BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'PIM activation authentication contexts' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
    }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'documents the check with a description, an example and its test page' {
        $path = Join-Path $PSScriptRoot '../../../tests/maester/entra/Test.MT.1319.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $function = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
        $help = $function.GetHelpContent()
        $help.Description | Should -Not -BeNullOrEmpty
        $help.Examples -join ' ' | Should -Match '\bMT\.1319\b'
        $help.Links -join ' ' | Should -Match 'https://maester\.dev/docs/tests/MT\.1319\b'
    }

    It 'replays <Scenario> as <Expected>' -ForEach @(
        @{ Scenario = 'pim-context-covered'; Expected = 'Passed'; State = 'enabled' }
        @{ Scenario = 'pim-context-report-only'; Expected = 'Failed'; State = 'report' }
    ) {
        $null = Enable-MtGraphFixture -Path $script:fixtures -Mode Replay -Scenario $Scenario
        $result = Invoke-MtTest -Id MT.1319 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        foreach ($text in 'Example Administrator', 'c1', 'Protect role activation', $State, 'mfa') {
            $result.ResultDetail.TestResult | Should -Match $text
        }
    }

    It 'returns <Expected> for <Case>' -ForEach @(
        @{ Case = 'context-off'; Expected = 'Skipped'; Reason = 'NotApplicable' }
        @{ Case = 'p1-only'; Expected = 'Skipped'; Reason = 'LicenseNotFound' }
        @{ Case = 'governance'; Expected = 'Passed' }
        @{ Case = 'no-policy'; Expected = 'Passed'; Detail = 'MFA|multifactor' }
        @{ Case = 'different-context'; Expected = 'Passed'; Detail = 'MFA|multifactor' }
        @{ Case = 'disabled'; Expected = 'Failed'; Detail = 'disabled' }
        @{ Case = 'role-only'; Expected = 'Failed' }
        @{ Case = 'excluded'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'excluded-on-limited-platform'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'outside'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'emergency-user'; Expected = 'Passed'; Detail = 'emergency' }
        @{ Case = 'emergency-group'; Expected = 'Passed'; Detail = 'emergency' }
        @{ Case = 'eligible-group'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'group-gap-then-denial'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'group-denial-then-gap'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'no-eligible-users'; Expected = 'Passed'; Detail = 'No user is currently eligible\.' }
        @{ Case = 'role-only-no-eligible-users'; Expected = 'Failed'; Detail = 'Only roles are targeted\.' }
        @{ Case = 'role-only-plans-403-no-eligible-users'; Expected = 'Investigate'; Detail = 'Only roles are targeted\.' }
        @{ Case = 'role-only-plans-403-eligible-user'; Expected = 'Investigate'; Detail = 'Only roles are targeted\.' }
        @{ Case = 'empty-eligible-group'; Expected = 'Passed'; Detail = 'No user is currently eligible\.' }
        @{ Case = 'unreadable-eligible-group'; Expected = 'Investigate' }
        @{ Case = 'report-only-no-eligible-users'; Expected = 'Failed'; Detail = 'report' }
        @{ Case = 'included-group'; Expected = 'Passed' }
        @{ Case = 'excluded-group'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'two-policies'; Expected = 'Passed' }
        @{ Case = 'two-policies-reversed'; Expected = 'Passed' }
        @{ Case = 'disabled-complement'; Expected = 'Failed'; Detail = 'Sam Example' }
        @{ Case = 'report-only-and-enabled'; Expected = 'Passed' }
        @{ Case = 'risk-and-unrestricted'; Expected = 'Passed' }
        @{ Case = 'compliant-device'; Expected = 'Passed'; Detail = 'compliantDevice|compliant device' }
        @{ Case = 'named-strength'; Expected = 'Passed'; Detail = 'Hardware key' }
        @{ Case = 'terms-of-use'; Expected = 'Passed'; Detail = 'terms of use' }
        @{ Case = 'partial'; Expected = 'Failed'; Detail = 'Sam Example' }
        @{ Case = 'escaped-names'; Expected = 'Failed' }
        @{ Case = 'limited-list'; Expected = 'Failed' }
        @{ Case = 'platform'; Expected = 'Investigate' }
        @{ Case = 'location'; Expected = 'Investigate' }
        @{ Case = 'device'; Expected = 'Investigate' }
        @{ Case = 'risk'; Expected = 'Investigate' }
        @{ Case = 'standalone-session'; Expected = 'Passed' }
        @{ Case = 'plan'; Expected = 'Passed'; Detail = 'Plan rule' }
        @{ Case = 'plan-exclusion'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'covered-plans-403'; Expected = 'Passed' }
        @{ Case = 'covered-plans-404'; Expected = 'Passed' }
        @{ Case = 'outside-unreadable-plans'; Expected = 'Investigate' }
        @{ Case = 'unreadable-plans'; Expected = 'Investigate' }
        @{ Case = 'unreadable-group'; Expected = 'Investigate' }
        @{ Case = 'unreadable-eligibility'; Expected = 'Investigate' }
        @{ Case = 'gap-and-unreadable-role'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Case = 'unreadable-role-and-gap'; Expected = 'Failed'; Detail = 'Alex Example' }
    ) {
        # Change only a private copy of the passing responses, keeping the real request keys.
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath "$script:fixtures/pim-context-covered" -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $calls = @{}
        foreach ($file in Get-ChildItem "$copy/graph/*.json") {
            $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
            $calls[$data.request.uri.Split('?')[0].Split('/')[-1]] = $data
        }
        $policies = $calls.policies.response.body
        $policy = $policies.value[0]
        $conditions = $policy.conditions
        $users = $conditions.users
        $pim = $calls.rolemanagementpolicyassignments.response.body
        $eligibility = $calls.roleeligibilityscheduleinstances
        $members = $eligibility.response.body
        $user = $members.value[0].principal
        $roleId = $pim.value[0].roleDefinitionId
        $otherId = 'fa4efa4e-0000-4000-8000-000000009804'
        $groupId = 'fa4efa4e-0000-4000-8000-000000009805'
        $accounts = @()
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }

        switch ($Case) {
            'context-off' { $pim.value[0].policy.rules[0].isEnabled = $false }
            'p1-only' {
                $calls.subscribedskus.response.body.value[0].servicePlans = @(@{
                    servicePlanName = 'AAD_PREMIUM'; servicePlanId = '41781fb2-bc02-4b7c-bd55-b576c07bb09d'; provisioningStatus = 'Success'
                })
            }
            'governance' {
                $calls.subscribedskus.response.body.value[0].servicePlans = @(@{
                    servicePlanName = 'Entra_Identity_Governance'; servicePlanId = 'e866a266-3cff-43a3-acca-0c90a7e00c8b'; provisioningStatus = 'Success'
                })
            }
            'no-policy' { $policies.value = @() }
            'different-context' {
                $conditions.applications.includeAuthenticationContextClassReferences = @('c10')
                $policy.state = 'disabled'
            }
            'disabled' { $policy.state = 'disabled' }
            'compliant-device' { $policy.grantControls.builtInControls = @('compliantDevice') }
            'terms-of-use' {
                $policy.grantControls.builtInControls = @()
                $policy.grantControls.termsOfUse = @('fa4efa4e-0000-4000-8000-000000009809')
            }
            'named-strength' {
                $policy.grantControls.builtInControls = @()
                $policy.grantControls.authenticationStrength = @{ id = 'fa4efa4e-0000-4000-8000-000000009808'; displayName = 'Hardware key' }
            }
            'role-only' { $users.includeUsers = @(); $users.includeRoles = @($roleId) }
            'excluded' { $users.excludeUsers = @($user.id) }
            'excluded-on-limited-platform' {
                $users.excludeUsers = @($user.id)
                $conditions.platforms = @{ includePlatforms = @('windows') }
            }
            'outside' { $users.includeUsers = @($otherId) }
            'emergency-user' {
                $users.excludeUsers = @($user.id)
                $accounts = @(@{ Type = 'User'; Id = $user.id })
                $null = New-MtGraphFixture @fixture -Uri ('v1.0/users/' + $user.id + '?$select=id,displayName') -Response $user
            }
            'emergency-group' {
                $accounts = @(@{ Type = 'Group'; Id = $groupId })
                $null = New-MtGraphFixture @fixture -Uri ("v1.0/groups/$groupId" + '?$select=id,displayName') -Response @{ id = $groupId; displayName = 'Emergency group' }
            }
            'no-eligible-users' { $members.value = @() }
            'role-only-no-eligible-users' {
                $members.value = @()
                $users.includeUsers = @()
                $users.includeRoles = @($roleId)
            }
            { $_ -in 'role-only-plans-403-no-eligible-users', 'role-only-plans-403-eligible-user' } {
                if ($Case -eq 'role-only-plans-403-no-eligible-users') { $members.value = @() }
                $users.includeUsers = @()
                $users.includeRoles = @($roleId)
                $calls.plans.response.status = 403
            }
            'report-only-no-eligible-users' {
                $members.value = @()
                $policy.state = 'enabledForReportingButNotEnforced'
            }
            { $_ -in 'empty-eligible-group', 'unreadable-eligible-group' } {
                $members.value[0].principalId = $groupId
                $members.value[0].principal = @{ id = $groupId; '@odata.type' = '#microsoft.graph.group'; displayName = 'Eligible group' }
                $uri = "v1.0/groups/$groupId/members"
                if ($Case -eq 'unreadable-eligible-group') {
                    $null = New-MtGraphFixture @fixture -Uri $uri @denied
                } else {
                    $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ value = @() }
                }
            }
            { $_ -in 'eligible-group', 'group-gap-then-denial', 'group-denial-then-gap' } {
                $members.value[0].principalId = $groupId
                $members.value[0].principal = @{ id = $groupId; '@odata.type' = '#microsoft.graph.group'; displayName = 'Eligible group' }
                $null = New-MtGraphFixture @fixture -Uri "v1.0/groups/$groupId/members" -Response @{ value = @($user) }
                $users.excludeUsers = @($user.id)
                if ($Case -ne 'eligible-group') {
                    $members.value += @{ roleDefinitionId = $roleId; principalId = $otherId; principal = @{
                        id = $otherId; '@odata.type' = '#microsoft.graph.group'; displayName = 'Unreadable group'
                    } }
                    $null = New-MtGraphFixture @fixture -Uri "v1.0/groups/$otherId/members" @denied
                    if ($Case -eq 'group-denial-then-gap') { [array]::Reverse($members.value) }
                }
            }
            'included-group' { $users.includeUsers = @(); $users.includeGroups = @($groupId) }
            'escaped-names' {
                $calls.roledefinitions.response.body.value[0].displayName = 'Role [A]'
                $policy.displayName = 'Require | verify'
                $user.displayName = 'Alex_Example'
                $users.excludeUsers = @($user.id)
            }
            'limited-list' {
                $users.includeUsers = @($otherId)
                $members.value = @(foreach ($n in 1..32) {
                    $id = 'fa4efa4e-0000-4000-8000-00000001{0:0000}' -f $n
                    @{ roleDefinitionId = $roleId; principalId = $id; principal = @{ id = $id; '@odata.type' = '#microsoft.graph.user'; displayName = "Member $n" } }
                })
            }
            'platform' { $conditions.platforms = @{ includePlatforms = @('windows') } }
            'location' { $conditions.locations = @{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } }
            'device' { $conditions.devices = @{ deviceFilter = @{ mode = 'exclude'; rule = 'device.isCompliant -eq True' } } }
            'risk' { $conditions.signInRiskLevels = @('high') }
            'covered-plans-403' { $calls.plans.response.status = 403 }
            'covered-plans-404' { $calls.plans.response.status = 404 }
            'outside-unreadable-plans' { $users.includeUsers = @($otherId); $calls.plans.response.status = 403 }
            'unreadable-plans' { $policies.value = @(); $calls.plans.response.status = 403 }
            'unreadable-eligibility' { $users.includeUsers = @($otherId); $eligibility.response.status = 403 }
        }
        if ($Case -in 'included-group', 'excluded-group', 'emergency-group', 'unreadable-group') {
            if ($Case -ne 'included-group') { $users.excludeGroups = @($groupId) }
            $uri = "v1.0/groups/$groupId/transitiveMembers" + '?$select=id'
            if ($Case -eq 'unreadable-group') {
                $null = New-MtGraphFixture @fixture -Uri $uri @denied
            } else {
                $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ value = @(@{ id = $user.id }) }
            }
        }
        if ($Case -in 'two-policies', 'two-policies-reversed', 'disabled-complement', 'partial') {
            $members.value += @{ roleDefinitionId = $roleId; principalId = $otherId; principal = @{
                id = $otherId; '@odata.type' = '#microsoft.graph.user'; displayName = 'Sam Example'
            } }
            $users.includeUsers = @($user.id)
        }
        if ($Case -in 'two-policies', 'two-policies-reversed', 'disabled-complement', 'report-only-and-enabled', 'risk-and-unrestricted') {
            $second = $policy | ConvertTo-Json -Depth 15 | ConvertFrom-Json -AsHashtable
            $second.id = 'fa4efa4e-0000-4000-8000-000000009806'
            $second.displayName = 'Second policy'
            if ($Case -eq 'report-only-and-enabled') { $policy.state = 'enabledForReportingButNotEnforced' }
            elseif ($Case -eq 'risk-and-unrestricted') { $conditions.signInRiskLevels = @('high') }
            else { $second.conditions.users.includeUsers = @($otherId) }
            if ($Case -eq 'disabled-complement') { $second.state = 'disabled' }
            $policies.value += $second
            if ($Case -eq 'two-policies-reversed') { [array]::Reverse($policies.value) }
        }
        if ($Case -in 'standalone-session', 'plan') {
            $policy.sessionControls = @{ signInFrequency = @{ isEnabled = $true; value = 1; type = 'hours' } }
        }
        if ($Case -in 'plan', 'plan-exclusion') {
            $planId = 'fa4efa4e-0000-4000-8000-000000009807'
            $policies.value = @()
            if ($Case -eq 'plan-exclusion') { $users.excludeUsers = @($user.id) }
            $calls.plans.response.body.value = @(@{ id = $planId; displayName = 'Activation'; sharedConditions = @{ users = $users } })
            $rule = @{
                id = $policy.id; displayName = 'Plan rule'; state = 'enabled'
                conditions = @{ applications = $conditions.applications; clientAppTypes = @('all') }
                controls = @{ grantControls = $policy.grantControls }
            }
            if ($Case -eq 'plan') { $rule.controls.sessionControls = $policy.sessionControls }
            $null = New-MtGraphFixture @fixture -Uri "beta/identity/conditionalAccess/plans/$planId/rules" -Response @{ value = @($rule) }
        }
        if ($Case -in 'gap-and-unreadable-role', 'unreadable-role-and-gap') {
            $users.excludeUsers = @($user.id)
            if ($Case -eq 'unreadable-role-and-gap') { $otherId = 'fa4efa4e-0000-4000-8000-000000009800' }
            $second = $pim.value[0] | ConvertTo-Json -Depth 15 | ConvertFrom-Json -AsHashtable
            $second.roleDefinitionId = $otherId
            $pim.value += $second
            if ($Case -eq 'unreadable-role-and-gap') { [array]::Reverse($pim.value) }
            $calls.roledefinitions.response.body.value += @{ id = $otherId; displayName = 'Other Administrator' }
            $null = New-MtGraphFixture @fixture -Uri $eligibility.request.uri.Replace($roleId, $otherId) @denied
        }

        foreach ($call in $calls.Values) {
            if ($call.response.status -eq 403) {
                $null = New-MtGraphFixture @fixture -Uri $call.request.uri @denied
            } elseif ($call.response.status -eq 404) {
                $null = New-MtGraphFixture @fixture -Uri $call.request.uri -StatusCode 404 -Response @{ error = @{ code = 'Request_ResourceNotFound'; message = 'Not found.' } }
            } else {
                $null = New-MtGraphFixture @fixture -Uri $call.request.uri -Response $call.response.body
            }
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $config = @{ GlobalSettings = @{ EmergencyAccessAccounts = $accounts } }
        $result = Invoke-MtTest -Id MT.1319 -Config $config -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        if ($Reason) { $result.ReasonCode | Should -Be $Reason }
        $message = $result.ResultDetail.TestResult
        if ($Detail) { $message | Should -Match $Detail }
        if ($Case -in 'standalone-session', 'plan') {
            $message | Should -Match 'signInFrequency'
            $message | Should -Not -Match 'Values'
        }
        if ($Case -like 'role-only-plans-403-*') {
            $message | Should -Match 'Policy plans could not be verified\.'
            $message | Should -Not -Match 'No user is currently eligible\.'
        }
        if ($Case -eq 'terms-of-use') { $message | Should -Not -Match $policy.grantControls.termsOfUse[0] }
        if ($Case -in 'unreadable-eligibility', 'unreadable-eligible-group', 'role-only-no-eligible-users') {
            $message | Should -Not -Match 'No user is currently eligible\.'
        }
        if ($Case -eq 'escaped-names') {
            foreach ($text in 'Role \[A\]', 'Require \| verify', 'Alex\_Example') {
                $message | Should -Match ([regex]::Escape($text))
            }
        }
        if ($Case -eq 'limited-list') {
            [regex]::Matches($message, 'Member \d+').Count | Should -Be 10
            $message | Should -Match '22'
        }
        if ($Case -eq 'different-context') { $message | Should -Not -Match 'Protect role activation' }
    }
}
