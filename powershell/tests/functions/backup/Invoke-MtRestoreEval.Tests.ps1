# Invoke-MtRestoreEval: the live restore evals (L1 to L5), run here against the emulated tenant, and the mock data
# they generate.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:TenantId = 'fa4efa4e-0000-4000-8000-0000000000ff'

    function New-EvalTenant([string] $Root) {
        $folder = Join-Path -Path $Root -ChildPath 'tenant'
        $null = New-Item -Path $folder -ItemType Directory -Force
        [ordered]@{ name = 'tenant'; context = [ordered]@{ tenantId = $script:TenantId; account = 'admin@fabrikam-test.example'; authType = 'Delegated'; environment = 'Global' } } |
            ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'scenario.json')
        [ordered]@{
            objects = @(
                [ordered]@{ type = 'entra/group'; key = 'fa4efa4e-0000-4000-8000-00000000d009'; object = [ordered]@{ id = 'fa4efa4e-0000-4000-8000-00000000d009'; displayName = 'Existing group'; mailNickname = 'existing'; mailEnabled = $false; securityEnabled = $true; groupTypes = @(); members = @(); owners = @() } }
                # Test objects of earlier runs: one that started long ago, which the sweep removes, and one of a run that may
                # still be going, which it leaves.
                [ordered]@{ type = 'entra/group'; key = 'fa4efa4e-0000-4000-8000-00000000d00a'; object = [ordered]@{ id = 'fa4efa4e-0000-4000-8000-00000000d00a'; displayName = 'MaesterRestoreEval-group-20200101T000000Z-aaaaaa'; mailNickname = 'old'; mailEnabled = $false; securityEnabled = $true; groupTypes = @(); members = @(); owners = @() } }
                [ordered]@{ type = 'entra/group'; key = 'fa4efa4e-0000-4000-8000-00000000d00b'; object = [ordered]@{ id = 'fa4efa4e-0000-4000-8000-00000000d00b'; displayName = "MaesterRestoreEval-group-$([datetime]::UtcNow.AddMinutes(-5).ToString('yyyyMMddTHHmmssZ'))-bbbbbb"; mailNickname = 'recent'; mailEnabled = $false; securityEnabled = $true; groupTypes = @(); members = @(); owners = @() } }
                [ordered]@{ type = 'entra/user'; key = 'fa4efa4e-0000-4000-8000-00000000a001'; object = [ordered]@{ id = 'fa4efa4e-0000-4000-8000-00000000a001'; displayName = 'Someone'; userPrincipalName = 'someone@fabrikam-test.example' } }
                [ordered]@{ type = 'entra/named-location-policy'; key = 'fa4efa4e-0000-4000-8000-00000000b009'; object = [ordered]@{ id = 'fa4efa4e-0000-4000-8000-00000000b009'; '@odata.type' = '#microsoft.graph.ipNamedLocation'; displayName = 'Office'; isTrusted = $true; ipRanges = @() } }
                [ordered]@{ type = 'entra/organization'; key = $script:TenantId; object = [ordered]@{ id = $script:TenantId; displayName = 'Fabrikam test'; verifiedDomains = @(@{ name = 'fabrikam-test.example' }, @{ name = 'fabrikamtest.onmicrosoft.com' }) } }
            )
        } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'live.json')
    }
}

Describe 'Invoke-MtRestoreEval' {
    BeforeAll {
        New-EvalTenant -Root $TestDrive
        $null = Enable-MtGraphFixture -Mode Emulate -Path $TestDrive -Scenario tenant
        $script:Emulator = & (Get-Module Maester) { $__MtSession.GraphFixture.Emulator }
        $script:Out = Join-Path -Path $TestDrive -ChildPath 'out'
        $script:Results = @(Invoke-MtRestoreEval -Type entra/group, entra/named-location-policy, entra/authorization-policy -TenantId $script:TenantId -TestTenant `
                -OutputPath $script:Out -GenerateMockData -VerifySeconds 5 -Confirm:$false -WarningAction SilentlyContinue 6>$null)
        $script:Report = Get-Content -LiteralPath $script:Results[0].Report -Raw
        $script:EmulatorAfter = & (Get-Module Maester) { $__MtSession.GraphFixture.Emulator }
    }

    It 'leaves the emulated tenant it was given on after replaying the mock data' {
        [object]::ReferenceEquals($script:EmulatorAfter, $script:Emulator) | Should -BeTrue
        (& (Get-Module Maester) { (Get-MgContext).TenantId }) | Should -Be $script:TenantId
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    It 'passes every live eval of <_>' -ForEach @('entra/group', 'entra/named-location-policy') {
        $result = $script:Results | Where-Object Type -EQ $_
        $result.Error | Should -BeNullOrEmpty
        $result.Status | Should -Be 'Passed'
        @($result.Evals | Where-Object Result -NE 'Passed' | ForEach-Object { "$($_.Id) $($_.Title): $($_.Result) $($_.Detail)" }) | Should -BeNullOrEmpty
        $expected = @(@('L1', 'L2', 'L3', 'L5') + @(if ($_ -eq 'entra/group') { 'L4' }) | Sort-Object)
        @($result.Evals.Id | Sort-Object -Unique) | Should -Be $expected
    }

    It 'skips a singleton, which has no object of its own to test' {
        $result = $script:Results | Where-Object Type -EQ 'entra/authorization-policy'
        $result.Status | Should -Be 'Skipped'
        $result.Error | Should -BeLike '*singleton*'
    }

    It 'leaves no test object behind and every other object as it was' {
        # The recent test object of another run stays; the old one is gone.
        @($script:Emulator.Keys('entra/group') | Sort-Object) | Should -Be @('fa4efa4e-0000-4000-8000-00000000d009', 'fa4efa4e-0000-4000-8000-00000000d00b')
        @($script:Emulator.Keys('entra/named-location-policy')) | Should -Be @('fa4efa4e-0000-4000-8000-00000000b009')
        ($script:Emulator.GetObject('entra/named-location-policy', 'fa4efa4e-0000-4000-8000-00000000b009') | ConvertFrom-Json).isTrusted | Should -BeTrue
        @($script:Emulator.Writes | Where-Object { $_.Path -match '00000000d009|00000000b009' }) | Should -BeNullOrEmpty
    }

    It 'writes mock data with fake ids, names and domains that replays offline' {
        $group = $script:Results | Where-Object Type -EQ 'entra/group'
        @($group.Scenarios | ForEach-Object { Split-Path -Path $_ -Leaf }) |
            Should -Be @('live-r1-no-change', 'live-r2-one-property', 'live-r4-members-removed', 'live-r3-deleted-undelete', 'live-r3-deleted-recreate', 'r7-bad-request')
        $text = (Get-ChildItem -Path $script:Out -Recurse -File -Filter '*.json' | Where-Object FullName -Like '*scenarios*' | Get-Content -Raw) -join "`n"
        $text | Should -Not -Match 'MaesterRestoreEval|fabrikam'
        $text | Should -Match 'Contoso restore eval group'
        $script:Report | Should -Not -Match 'offline replay differs|still look real'
        $script:Report | Should -Match '\| entra/group \| L4 Children \(members\) \| Passed \|'
        $script:Report | Should -Not -Match ([regex]::Escape($script:TenantId))
        foreach ($folder in @($group.Scenarios)) {
            @(& (Get-Module Maester) { param($f) Test-MtRestoreEvalScenario -Folder $f } $folder) | Should -BeNullOrEmpty
        }
    }

    It 'writes the expected writes Graph accepted for a recreate, with the id the emulator gives' {
        $folder = @(($script:Results | Where-Object Type -EQ 'entra/group').Scenarios | Where-Object { $_ -like '*live-r3-deleted-recreate' })[0]
        $requests = Get-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'expected-requests.json') -Raw | ConvertFrom-Json
        @($requests | ForEach-Object { "$($_.method) $($_.path) $($_.status)" }) |
            Should -Be @('POST /groups 201', 'POST /groups/fa4efa4e-eeee-4000-8000-000000000001/members/$ref 204')
        $requests[0].body.displayName | Should -Be 'Contoso restore eval group'
    }
}

Describe 'Invoke-MtRestoreEval safety' {
    BeforeAll {
        New-EvalTenant -Root $TestDrive
        $null = Enable-MtGraphFixture -Mode Emulate -Path $TestDrive -Scenario tenant
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    It 'stops unless the tenant id is the connected tenant' {
        { Invoke-MtRestoreEval -TenantId 'fa4efa4e-0000-4000-8000-0000000000aa' -TestTenant -OutputPath $TestDrive -Confirm:$false } | Should -Throw '*not fa4efa4e-0000-4000-8000-0000000000aa*'
    }

    It 'never deletes an object that is not a test object' {
        {
            & (Get-Module Maester) {
                Remove-MtRestoreEvalObject -Recipe (Get-MtRestoreRecipe)['entra/group'] -Key 'fa4efa4e-0000-4000-8000-00000000d009' -Confirm:$false
            }
        } | Should -Throw '*not a MaesterRestoreEval- test object*'
        $emulator = & (Get-Module Maester) { $__MtSession.GraphFixture.Emulator }
        @($emulator.Keys('entra/group')) | Should -Contain 'fa4efa4e-0000-4000-8000-00000000d009'
    }

    It 'writes nothing with -WhatIf' {
        $emulator = & (Get-Module Maester) { $__MtSession.GraphFixture.Emulator }
        $null = Invoke-MtRestoreEval -Type entra/group -TenantId $script:TenantId -TestTenant -OutputPath (Join-Path -Path $TestDrive -ChildPath 'whatif') -WhatIf 6>$null
        @($emulator.Writes).Count | Should -Be 0
    }
}
