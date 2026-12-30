BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'Time conditions in enabled Conditional Access policies' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
    }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'returns <Expected> for <Case>' -ForEach @(
        @{ Case = 'weekdays'; Expected = 'Failed'; Detail = '\[Require MFA on weekdays\]\(\S+/policyId/fa4efa4e-0000-4000-8000-000000000902\) applies only on Monday, Tuesday, Wednesday, Thursday, Friday, from 08\\:00 to 18\\:00 .*UTC' }
        @{ Case = 'weekend-off'; Expected = 'Failed'; Detail = "doesn't apply on Saturday, Sunday, all day" }
        @{ Case = 'include-range'; Expected = 'Failed'; Detail = 'applies only from 2026-04-02T12\\:00\\:00 to 2026-04-22T12\\:00\\:00' }
        @{ Case = 'exclude-range'; Expected = 'Failed'; Detail = "doesn't apply from 2026-04-02T12\\:00\\:00" }
        @{ Case = 'two-limits'; Expected = 'Failed'; Detail = "applies only on Monday.+ and doesn't apply on Saturday" }
        @{ Case = 'two-policies'; Expected = 'Failed'; Detail = '(?s)Require MFA on weekdays.+Second policy' }
        @{ Case = 'escaped-name'; Expected = 'Failed'; Detail = [regex]::Escape('MFA \[pilot\] \| weekdays') }
        @{ Case = 'plan-rule'; Expected = 'Failed'; Detail = 'Night plan.+/planId/fa4efa4e-0000-4000-8000-000000000903' }
        @{ Case = 'shared-by-plan'; Expected = 'Failed'; Detail = 'Night plan' }
        @{ Case = 'limited-and-plans-denied'; Expected = 'Failed'; Detail = 'could not read' }
        @{ Case = 'plans-denied'; Expected = 'Investigate'; Detail = 'could not read' }
        @{ Case = 'unknown-form'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'all-times'; Expected = 'Passed'; Detail = 'Well done\. No enabled Conditional Access policy has a hidden schedule\.' }
        @{ Case = 'unknown-exclusion'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'missing-days'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'missing-end'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'invalid-hour'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'missing-date'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'invalid-date'; Expected = 'Investigate'; Detail = "can't read" }
        @{ Case = 'unknown-and-known'; Expected = 'Failed'; Detail = "(?s)Monday.+can't read" }
        @{ Case = 'offset-range'; Expected = 'Failed'; Detail = 'from 2026-04-02T07\\:00\\:00Z to 2026-04-22T12\\:00\\:00Z' }
        @{ Case = 'fractional-seconds'; Expected = 'Failed'; Detail = 'from 08\\:00 to 18\\:00 ' }
        @{ Case = 'seven-days'; Expected = 'Failed'; Detail = '(?s)hidden schedule.+Monday.+Sunday, all day' }
        @{ Case = 'null'; Expected = 'Passed' }
        @{ Case = 'absent'; Expected = 'Passed' }
        @{ Case = 'policy-off'; Expected = 'Passed' }
        @{ Case = 'report-only'; Expected = 'Passed' }
        @{ Case = 'policies-denied'; Expected = 'Skipped'; Reason = 'NotAuthorized' }
        @{ Case = 'server-error'; Expected = 'Error' }
    ) {
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath "$script:fixtures/badly-configured" -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $call = Get-Content "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json" -Raw | ConvertFrom-Json -AsHashtable
        $body = $call.response.body
        $policy = $body.value | Where-Object displayName -EQ 'Require MFA on weekdays'
        $times = $policy.conditions.times
        $weekend = @{ daysOfWeek = @('saturday', 'sunday'); timeZone = 'UTC'; allDay = $true }
        $range = @{ startDateTime = '2026-04-02T12:00:00'; endDateTime = '2026-04-22T12:00:00' }
        $planId = 'fa4efa4e-0000-4000-8000-000000000903'
        $plans = 'beta/identity/conditionalAccess/plans'
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }

        switch ($Case) {
            { $_ -in 'weekend-off', 'include-range', 'exclude-range', 'unknown-form', 'all-times' } { $times.includeDays = $null }
            { $_ -in 'weekend-off', 'exclude-range', 'all-times' } { $times.includeAllTimes = $true }
            { $_ -in 'weekend-off', 'two-limits' } { $times.excludeDays = $weekend }
            'include-range' { $times.includeRange = $range }
            'exclude-range' { $times.excludeRange = $range }
            'unknown-exclusion' {
                $times.includeDays = $null
                $times.includeAllTimes = $true
                $times.futureExclusion = @{ days = @('tuesday') }
            }
            'missing-days' { $times.includeDays.daysOfWeek = @() }
            'missing-end' { $times.includeDays.endTime = $null }
            'invalid-hour' { $times.includeDays.startTime = '29:00:00' }
            'unknown-and-known' { $times.excludeRange = @{ future = 'unknown' } }
            { $_ -in 'missing-date', 'invalid-date', 'offset-range' } {
                $times.includeDays = $null
                $times.includeRange = $range
            }
            'missing-date' { $range.endDateTime = $null }
            'invalid-date' { $range.startDateTime = '2026-02-31T12:00:00' }
            'offset-range' {
                $range.startDateTime = '2026-04-02T12:00:00+05:00'
                $range.endDateTime = '2026-04-22T12:00:00Z'
            }
            'fractional-seconds' { $times.includeDays.startTime = '08:00:00.0000000' }
            'seven-days' {
                $times.includeDays.daysOfWeek += 'saturday', 'sunday'
                $times.includeDays.allDay = $true
            }
            'null' { $policy.conditions.times = $null }
            'absent' { $policy.conditions.Remove('times') }
            'policy-off' { $policy.state = 'disabled' }
            'report-only' { $policy.state = 'enabledForReportingButNotEnforced' }
            'escaped-name' { $policy.displayName = 'MFA [pilot] | weekdays' }
            'two-policies' {
                $other = $policy | ConvertTo-Json -Depth 12 | ConvertFrom-Json -AsHashtable
                $other.id = 'fa4efa4e-0000-4000-8000-000000000904'
                $other.displayName = 'Second policy'
                $body.value += $other
            }
            { $_ -in 'plan-rule', 'shared-by-plan' } {
                $body.value = @($body.value | Where-Object displayName -NE $policy.displayName)
                $plan = @{ id = $planId; displayName = 'Night plan'; sharedConditions = @{ users = $policy.conditions.users } }
                $rule = @{
                    id = $policy.id; displayName = 'MFA'; state = 'enabled'
                    conditions = @{ applications = $policy.conditions.applications; clientAppTypes = @('all'); times = $times }
                    controls = @{ grantControls = $policy.grantControls }
                }
                if ($Case -eq 'shared-by-plan') {
                    $plan.sharedConditions.times = $times
                    $rule.conditions.times = $null
                }
                $null = New-MtGraphFixture @fixture -Uri $plans -Response @{ value = @($plan) }
                $null = New-MtGraphFixture @fixture -Uri "$plans/$planId/rules" -Response @{ value = @($rule) }
            }
            { $_ -in 'plans-denied', 'limited-and-plans-denied' } {
                if ($Case -eq 'plans-denied') { $policy.conditions.times = $null }
                $null = New-MtGraphFixture @fixture -Uri $plans @denied
            }
        }
        if ($Case -eq 'policies-denied') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri @denied
        } elseif ($Case -eq 'server-error') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -StatusCode 500 -Response @{ error = @{ code = 'InternalServerError'; message = 'Server error.' } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -Response $body
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $result = Invoke-MtTest -Id MT.9878 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        if ($Detail) { $result.ResultDetail.TestResult | Should -Match $Detail }
        if ($Reason) { $result.ResultDetail.TestSkipped | Should -Be $Reason }
    }
}
