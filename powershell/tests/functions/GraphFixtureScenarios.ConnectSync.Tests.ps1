BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'User accounts in the two directory synchronization roles' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It 'replays <Scenario> as <Expected>' -ForEach @(
        @{ Scenario = 'connect-sync-application'; Expected = 'Passed'; Detail = '^Well done\.' }
        @{ Scenario = 'connect-sync-user'; Expected = 'Failed'; Detail = '2024-09-14.+left over' }
    ) {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario $Scenario
        $result = Invoke-MtTest -Id MT.9877 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        $result.ResultDetail.TestResult.TrimStart() | Should -Match $Detail
    }

    It 'returns <Expected> for <Case>' -ForEach @(
        @{ Case = 'synced-no-users'; Expected = 'Passed'; Detail = 'Well done\.' }
        @{ Case = 'not-synced'; Expected = 'Skipped'; Skip = 'NotApplicable' }
        @{ Case = 'not-synced-with-user'; Expected = 'Failed' }
        @{ Case = 'second-role'; Expected = 'Failed'; Detail = 'SRV01' }
        @{ Case = 'both-roles'; Expected = 'Failed' }
        @{ Case = 'disabled'; Expected = 'Passed'; Detail = 'SRV01.+disabled.+removing' }
        @{ Case = 'cloud-sync'; Expected = 'Passed'; Detail = 'ADToAADSyncServiceAccount.+Cloud Sync' }
        @{ Case = 'similar-name'; Expected = 'Failed' }
        @{ Case = 'recent'; Expected = 'Failed'; Detail = 'may still use it.+\*\*SRV01\*\*' }
        @{ Case = 'failed-attempts'; Expected = 'Failed'; Detail = '2024-09-14.+left over' }
        @{ Case = 'no-activity'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'no-success'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'null-date'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'empty'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'invalid-date'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'no-premium'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'activity-denied'; Expected = 'Failed'; Detail = "couldn't see when" }
        @{ Case = 'custom'; Expected = 'Failed'; Detail = [regex]::Escape('sync\_ops\@contoso.onmicrosoft.com') }
        @{ Case = 'two-servers'; Expected = 'Failed' }
        @{ Case = 'one-disabled'; Expected = 'Failed'; Detail = 'SRV02.+disabled' }
        @{ Case = 'cloud-and-user'; Expected = 'Failed'; Detail = 'Cloud Sync' }
        @{ Case = 'first-denied'; Expected = 'Failed'; Detail = 'SRV02.+may still use it' }
        @{ Case = 'one-denied'; Expected = 'Failed'; Detail = "couldn't read" }
        @{ Case = 'denied-and-disabled'; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Case = 'other-role-only'; Expected = 'Failed'; Detail = 'DirectorySynchronizationAccounts' }
        @{ Case = 'role-denied'; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Case = 'one-role-denied'; Expected = 'Failed'; Detail = 'OnPremisesDirectorySyncAccount' }
        @{ Case = 'user-denied'; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Case = 'invalid-status'; Expected = 'Error' }
        @{ Case = 'missing-user'; Expected = 'Error' }
    ) {
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath "$script:fixtures/connect-sync-user" -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $firstRole = 'd29b2b05-8046-44ba-8758-1e26182fcf32'
        $otherRole = 'a92aed5d-d78a-4d16-b381-09adb37eb3b0'
        $calls = @{}
        foreach ($file in Get-ChildItem "$copy/graph/*.json") {
            $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
            $key = switch -Wildcard ($data.request.uri) {
                "*$firstRole*" { 'first' }
                "*$otherRole*" { 'other' }
                'v1.0/users/*' { 'user' }
                default { $data.request.uri.Split('/')[-1] }
            }
            $calls[$key] = $data
        }

        $assignment = $calls.first.response.body.value[0]
        $user = $calls.user.response.body
        $recent = [datetime]::UtcNow.AddDays(-1)
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }
        $basic = $calls.user.request.uri.Replace(',signInActivity', '')

        switch ($Case) {
            { $_ -in 'synced-no-users', 'not-synced' } { $calls.first.response.body.value = @() }
            { $_ -in 'not-synced', 'not-synced-with-user' } { $calls.organization.response.body.value[0].onPremisesSyncEnabled = $false }
            { $_ -in 'second-role', 'both-roles', 'other-role-only' } {
                $copyAssignment = $assignment | ConvertTo-Json -Depth 8 | ConvertFrom-Json -AsHashtable
                $copyAssignment.roleDefinitionId = $otherRole
                $copyAssignment.id = 'fa4efa4e-0000-4000-8000-000000009872'
                $calls.other.response.body.value = @($copyAssignment)
                if ($Case -eq 'second-role') { $calls.first.response.body.value = @() }
                if ($Case -eq 'other-role-only') { $calls.first.response.status = 403 }
            }
            'disabled' { $user.accountEnabled = $false }
            'cloud-sync' { $user.userPrincipalName = 'ADToAADSyncServiceAccount@contoso.onmicrosoft.com' }
            'similar-name' { $user.userPrincipalName = 'ADToAADSyncServiceAccount2@contoso.onmicrosoft.com' }
            'recent' { $user.signInActivity.lastSuccessfulSignInDateTime = $recent }
            'failed-attempts' {
                $user.signInActivity.lastSignInDateTime = $recent
                $user.signInActivity.lastNonInteractiveSignInDateTime = $recent
            }
            'no-activity' { $user.Remove('signInActivity') }
            'no-success' { $user.signInActivity = @{ lastSignInDateTime = $recent } }
            'null-date' { $user.signInActivity.lastSuccessfulSignInDateTime = $null }
            'empty' { $user.signInActivity.lastSuccessfulSignInDateTime = '' }
            'invalid-date' { $user.signInActivity.lastSuccessfulSignInDateTime = 'unavailable' }
            { $_ -in 'no-premium', 'activity-denied', 'user-denied' } {
                $calls.user.response.status = 403
                if ($Case -eq 'no-premium') {
                    $calls.subscribedskus.response.body.value = @()
                    $denied.Response.error.code = 'Authentication_RequestFromNonPremiumTenantOrB2CTenant'
                }
                if ($Case -eq 'user-denied') {
                    $null = New-MtGraphFixture @fixture -Uri $basic @denied
                } else {
                    $user.Remove('signInActivity')
                    $null = New-MtGraphFixture @fixture -Uri $basic -Response $user
                }
            }
            'custom' { $user.userPrincipalName = 'sync_ops@contoso.onmicrosoft.com' }
            { $_ -in 'two-servers', 'one-disabled', 'cloud-and-user', 'first-denied', 'one-denied', 'denied-and-disabled' } {
                $second = $user | ConvertTo-Json -Depth 8 | ConvertFrom-Json -AsHashtable
                $second.id = 'fa4efa4e-0000-4000-8000-000000009878'
                $second.userPrincipalName = 'Sync_SRV02_123456789012@contoso.onmicrosoft.com'
                $second.signInActivity.lastSuccessfulSignInDateTime = $recent
                if ($Case -eq 'one-disabled') { $second.accountEnabled = $false }
                if ($Case -eq 'cloud-and-user') { $second.userPrincipalName = 'ADToAADSyncServiceAccount@contoso.onmicrosoft.com' }
                $calls.other.response.body.value = @(@{
                    id = 'fa4efa4e-0000-4000-8000-000000009873'; roleDefinitionId = $otherRole; principalId = $second.id
                    principal = @{ id = $second.id; '@odata.type' = '#microsoft.graph.user'; displayName = $assignment.principal.displayName }
                })
                $uri = $calls.user.request.uri.Replace($user.id, $second.id)
                if ($Case -eq 'first-denied') {
                    $calls.user.response.status = 403
                    $null = New-MtGraphFixture @fixture -Uri $basic @denied
                }
                if ($Case -in 'one-denied', 'denied-and-disabled') {
                    if ($Case -eq 'denied-and-disabled') { $user.accountEnabled = $false }
                    $null = New-MtGraphFixture @fixture -Uri $uri @denied
                    $null = New-MtGraphFixture @fixture -Uri $uri.Replace(',signInActivity', '') @denied
                } else {
                    $null = New-MtGraphFixture @fixture -Uri $uri -Response $second
                }
            }
            'role-denied' { $calls.first.response.status = 403 }
            'one-role-denied' { $calls.other.response.status = 403 }
            'invalid-status' { $user.accountEnabled = $null }
            'missing-user' {
                $calls.user.response.status = 404
                $calls.user.response.body = @{ error = @{ code = 'Request_ResourceNotFound'; message = 'User not found.' } }
            }
        }

        foreach ($call in $calls.Values) {
            if ($call.response.status -eq 403) {
                $null = New-MtGraphFixture @fixture -Uri $call.request.uri @denied
            } else {
                $null = New-MtGraphFixture @fixture -Uri $call.request.uri -StatusCode $call.response.status -Response $call.response.body
            }
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $result = Invoke-MtTest -Id MT.9877 -Config @{} -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $result.Result | Should -Be $Expected
        $text = $result.ResultDetail.TestResult
        if ($Skip) { $result.ResultDetail.TestSkipped | Should -Be $Skip }
        if ($Detail) { $text | Should -Match $Detail }
        if ($Case -eq 'custom') { $text | Should -Not -Match 'name points to' }
        if ($Case -eq 'both-roles') { [regex]::Matches($text, '123456789012').Count | Should -Be 1 }
        if ($Case -eq 'recent') { $text | Should -Match $recent.ToString('yyyy-MM-dd') }
        if ($Case -eq 'two-servers') {
            $text | Should -Match 'SRV01.+2024-09-14.+left over'
            $text | Should -Match 'SRV02.+may still use it'
            $text | Should -Not -Match 'On-Premises Directory Synchronization Service Account'
        }
    }
}
