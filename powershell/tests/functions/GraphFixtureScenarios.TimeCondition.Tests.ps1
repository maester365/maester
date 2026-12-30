BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'Time conditions in enabled Conditional Access policies' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        $script:culture = [cultureinfo]::CurrentCulture
    }
    AfterEach {
        [cultureinfo]::CurrentCulture = $script:culture
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'returns <Expected> for <Case>' -ForEach @(
        @{ Case = 'weekdays'; Expected = 'Failed'; Detail = '\[Require MFA on weekdays\]\(\S+/policyId/fa4efa4e-0000-4000-8000-000000000902\) applies only on Monday, Tuesday, Wednesday, Thursday, Friday, from 08\\:00 to 18\\:00 .*UTC' }
        @{ Case = 'weekend-off'; Expected = 'Failed'; Detail = "doesn't apply on Saturday, Sunday, all day .*Romance Standard Time" }
        @{ Case = 'include-range'; Expected = 'Failed'; Detail = 'applies only from 2027-02-03 07\\:05 to 2027-12-31 23\\:59 .*Romance Standard Time' }
        @{ Case = 'exclude-range'; Expected = 'Failed'; Detail = "doesn't apply from 2027-02-03 07\\:05" }
        @{ Case = 'range-without-weekends'; Expected = 'Failed'; Detail = "applies only from 2027-02-03.+ and doesn't apply on Saturday|doesn't apply on Saturday.+ and applies only from 2027-02-03" }
        @{ Case = 'two-policies'; Expected = 'Failed'; Detail = '(?s)Require MFA on weekdays.+Second policy' }
        @{ Case = 'escaped-name'; Expected = 'Failed'; Detail = [regex]::Escape('MFA \[pilot\] \| weekdays') }
        @{ Case = 'unknown-exclusion'; Expected = 'Failed'; Detail = "doesn't apply at times that Maester can't read" }
        @{ Case = 'plan-rule'; Expected = 'Failed'; Detail = "Night plan.+/planId/fa4efa4e-0000-4000-8000-000000000903.+Microsoft Graph doesn't return its days or hours" }
        @{ Case = 'shared-by-plan'; Expected = 'Failed'; Detail = "Night plan.+Microsoft Graph doesn't return its days or hours" }
        @{ Case = 'limited-and-plans-denied'; Expected = 'Failed'; Detail = '(?s)Require MFA on weekdays.+could not read' }
        @{ Case = 'plans-denied'; Expected = 'Investigate'; Detail = 'could not read' }
        @{ Case = 'all-times'; Expected = 'Passed' }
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
        # The shapes below are the ones Microsoft Graph returns, US dates included.
        $weekend = @{ daysOfWeek = @('saturday', 'sunday'); timeZone = 'Romance Standard Time'; startTime = $null; endTime = $null; allDay = $true }
        $range = @{ timeZone = 'Romance Standard Time'; startDateTime = '2/3/2027 7:05:00 AM'; endDateTime = '12/31/2027 11:59:00 PM' }
        $planId = 'fa4efa4e-0000-4000-8000-000000000903'
        $plans = 'beta/identity/conditionalAccess/plans'
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }

        switch ($Case) {
            { $_ -notin 'weekdays', 'two-policies', 'escaped-name', 'policy-off', 'report-only', 'limited-and-plans-denied' } { $times.includeDays = $null }
            { $_ -in 'weekend-off', 'exclude-range', 'unknown-exclusion', 'all-times' } { $times.includeAllTimes = $true }
            { $_ -in 'weekend-off', 'range-without-weekends' } { $times.excludeDays = $weekend }
            { $_ -in 'include-range', 'range-without-weekends' } { $times.includeRange = $range }
            # A French computer reads 2/3 as 2 March.
            { $_ -in 'include-range', 'exclude-range' } { [cultureinfo]::CurrentCulture = 'fr-FR' }
            'exclude-range' { $times.excludeRange = $range }
            'unknown-exclusion' { $times.excludeHolidays = @{ country = 'FR' } }
            { $_ -in 'null', 'plans-denied' } { $policy.conditions.times = $null }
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
                $plan = @{ id = $planId; displayName = 'Night plan'; sharedConditions = @{ users = $policy.conditions.users; times = $null } }
                $rule = @{
                    id = $policy.id; displayName = 'MFA'; state = 'enabled'
                    conditions = @{ applications = $policy.conditions.applications; clientAppTypes = @('all'); times = $null }
                    controls = @{ grantControls = $policy.grantControls }
                }
                $holder = if ($Case -eq 'plan-rule') { $rule.conditions } else { $plan.sharedConditions }
                $holder.times = $times
                $null = New-MtGraphFixture @fixture -Uri $plans -Response @{ value = @($plan) }
                $null = New-MtGraphFixture @fixture -Uri "$plans/$planId/rules" -Response @{ value = @($rule) }
            }
            { $_ -in 'plans-denied', 'limited-and-plans-denied' } { $null = New-MtGraphFixture @fixture -Uri $plans @denied }
        }
        if ($Case -eq 'policies-denied') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri @denied
        } elseif ($Case -eq 'server-error') {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -StatusCode 500 -Response @{ error = @{ code = 'InternalServerError'; message = 'Server error.' } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $call.request.uri -Response $body
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $result = Invoke-MtTest -Id MT.1326 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        if ($Detail) { $result.ResultDetail.TestResult | Should -Match $Detail }
        if ($Reason) { $result.ResultDetail.TestSkipped | Should -Be $Reason }
    }
}
