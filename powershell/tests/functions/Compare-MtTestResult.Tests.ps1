BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    function New-ResultFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper.')]
        param([string]$Folder, [string]$Name, [datetime]$ExecutedAt, [hashtable]$States, [hashtable]$Extra = @{})
        $report = [ordered]@{
            Account = 'a'; Blocks = @(); CurrentVersion = '1'; ExecutedAt = $ExecutedAt.ToString('o'); ErrorCount = 0; FailedCount = 0
            InvestigateCount = 0; LatestVersion = '1'; NotRunCount = 0; PassedCount = 0; Result = 'Passed'; SkippedCount = 0
            TenantId = 'tenant-1'; TenantName = 'Contoso'; TotalCount = $States.Count
            Tests = @($States.GetEnumerator() | ForEach-Object { [ordered]@{ Name = $_.Key; Result = $_.Value } })
        }
        foreach ($key in $Extra.Keys) { $report[$key] = $Extra[$key] }
        $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Folder $Name)
    }
}

Describe 'Compare-MtTestResult' -Tag 'Unit' {
    BeforeEach {
        $script:folder = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "mt-compare-$([guid]::NewGuid())")
    }

    AfterEach {
        Remove-Item -LiteralPath $script:folder -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'compares result files that carry more properties than the required ones' {
        $extra = @{ TotalDuration = '00:01:00'; SystemInfo = @{ OS = 'Linux' }; SchemaVersion = '2' }
        New-ResultFile -Folder $script:folder -Name 'TestResults-1.json' -ExecutedAt '2026-01-01' -States @{ T1 = 'Passed'; T2 = 'Passed' } -Extra $extra
        New-ResultFile -Folder $script:folder -Name 'TestResults-2.json' -ExecutedAt '2026-02-01' -States @{ T1 = 'Failed'; T2 = 'Passed' } -Extra $extra

        $delta = @(Compare-MtTestResult -BaseDir $script:folder)

        $delta.Name | Should -Contain 'T1'
        ($delta | Where-Object Name -eq 'T1' | Select-Object -First 1).PriorState | Should -Be 'Passed'
    }

    It 'still compares files that have exactly the required properties' {
        New-ResultFile -Folder $script:folder -Name 'TestResults-1.json' -ExecutedAt '2026-01-01' -States @{ T1 = 'Passed' }
        New-ResultFile -Folder $script:folder -Name 'TestResults-2.json' -ExecutedAt '2026-02-01' -States @{ T1 = 'Failed' }

        @(Compare-MtTestResult -BaseDir $script:folder).Name | Should -Contain 'T1'
    }

    It 'reports additions when the previous file has an empty Tests list and no TotalCount' {
        New-ResultFile -Folder $script:folder -Name 'TestResults-1.json' -ExecutedAt '2026-01-01' -States @{}
        New-ResultFile -Folder $script:folder -Name 'TestResults-2.json' -ExecutedAt '2026-02-01' -States @{ T1 = 'Passed' }
        $path = Join-Path $script:folder 'TestResults-1.json'
        $empty = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $empty.PSObject.Properties.Remove('TotalCount')
        $empty | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path

        $delta = @(Compare-MtTestResult -BaseDir $script:folder)
        $delta | Should -HaveCount 1
        $delta[0].Name | Should -Be 'T1'
        $delta[0].PriorState | Should -BeNullOrEmpty
        $delta[0].NewState | Should -Be 'Passed'
    }

    It 'skips a file that lacks a required property' {
        New-ResultFile -Folder $script:folder -Name 'TestResults-1.json' -ExecutedAt '2026-01-01' -States @{ T1 = 'Passed' }
        $broken = Get-Content (Join-Path $script:folder 'TestResults-1.json') -Raw | ConvertFrom-Json
        $broken.PSObject.Properties.Remove('TenantId')
        $broken | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $script:folder 'TestResults-2.json')

        $warnings = @()
        @(Compare-MtTestResult -BaseDir $script:folder -WarningAction SilentlyContinue -WarningVariable warnings) | Should -BeNullOrEmpty

        ($warnings -join "`n") | Should -Match 'TenantId'
        ($warnings -join "`n") | Should -Match 'TestResults-2\.json'
    }
}

Describe 'Compare-MtTestResult by test identity' -Tag 'Unit' {
    BeforeEach {
        $script:prior = [pscustomobject]@{
            CatalogVersion = '3.0.0'
            Tests          = @([pscustomobject]@{
                Id         = 'MT.1157'
                Name       = 'MT.1157: CPU load'
                Result     = 'Passed'
                Parameters = @(
                    [pscustomobject]@{ Name = 'MinimumCpuLoadFactorPercent'; Value = 20; Source = 'Default' }
                    [pscustomobject]@{ Name = 'MaximumCpuLoadFactorPercent'; Value = 30; Source = 'Default' }
                )
            })
        }
        $script:new = $script:prior | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    }

    It 'reports a relaxed threshold even when both runs passed, without returning parameter values' {
        $new.Tests[0].Parameters[1].Value = 40
        $new.Tests[0].Parameters[1].Source = 'TestSettings'
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 1
        $delta[0].Id | Should -Be 'MT.1157'
        $delta[0].PriorState | Should -Be 'Passed'
        $delta[0].NewState | Should -Be 'Passed'
        $delta[0].ChangedParameters | Should -Be @('MaximumCpuLoadFactorPercent')
        ($delta | ConvertTo-Json -Depth 10) | Should -Not -Match '30|40'
    }

    It 'ignores an unchanged parameter named Keys' {
        $prior.Tests[0].Parameters[0].Name = 'Keys'
        $new.Tests[0].Parameters[0].Name = 'Keys'
        Compare-MtTestResult -PriorTest $prior -NewTest $new | Should -BeNullOrEmpty
    }

    It 'reports a changed parameter named Keys by its exact name' {
        $prior.Tests[0].Parameters[0].Name = 'Keys'
        $new.Tests[0].Parameters[0].Name = 'Keys'
        $new.Tests[0].Parameters[0].Value = 25
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 1
        $delta[0].ChangedParameters | Should -BeExactly @('Keys')
    }

    It 'ignores a title change and parameter order or provenance alone' {
        $new.Tests[0].Name = 'MT.1157: Updated title'
        $new.Tests[0].Parameters[0].Source = 'TestSettings'
        [array]::Reverse($new.Tests[0].Parameters)
        Compare-MtTestResult -PriorTest $prior -NewTest $new | Should -BeNullOrEmpty
    }

    It 'matches a legacy ID prefix to the current ID and keeps the new title' {
        $prior.Tests[0] = [pscustomobject]@{ Name = 'MT.1157: Old title'; Result = 'Failed' }
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningAction SilentlyContinue)
        $delta | Should -HaveCount 1
        $delta[0].Name | Should -Be $new.Tests[0].Name
        $delta[0].PriorState | Should -Be 'Failed'
        $delta[0].NewState | Should -Be 'Passed'
        $delta[0].ChangedParameters | Should -BeNullOrEmpty
    }

    It 'does not merge different IDs with the same title, including family instances' {
        $prior.Tests[0].Id = 'CHECK.1.A'
        $new.Tests[0].Id = 'CHECK.1.B'
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 2
        ($delta | Where-Object Id -eq 'CHECK.1.A').NewState | Should -BeNullOrEmpty
        ($delta | Where-Object Id -eq 'CHECK.1.B').PriorState | Should -BeNullOrEmpty
    }

    It 'warns about duplicate IDs instead of pairing rows arbitrarily' {
        $new.Tests += $new.Tests[0]
        $warnings = @()
        Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeNullOrEmpty
        ($warnings -join ' ') | Should -Match 'duplicate.*MT\.1157'
    }

    It 'reports added, removed and changed settings once alongside a state change' {
        $new.Tests[0].Parameters = @(
            [pscustomobject]@{ Name = 'MinimumCpuLoadFactorPercent'; Value = 25 }
            [pscustomobject]@{ Name = 'NewSetting'; Value = $false }
        )
        $new.Tests[0].Result = 'Failed'
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 1
        $delta[0].ChangedParameters | Sort-Object | Should -Be @('MaximumCpuLoadFactorPercent', 'MinimumCpuLoadFactorPercent', 'NewSetting')
        $delta[0].NewState | Should -Be 'Failed'
    }

    It 'compares structured values by content, retaining array order and JSON types' {
        $prior.Tests[0].Parameters[0].Value = @([pscustomobject]@{ A = 1; B = $false })
        $new.Tests[0].Parameters[0].Value = @([pscustomobject]@{ B = $false; A = 1 })
        Compare-MtTestResult -PriorTest $prior -NewTest $new | Should -BeNullOrEmpty
        $new.Tests[0].Parameters[0].Value[0].A = '1'
        (Compare-MtTestResult -PriorTest $prior -NewTest $new).ChangedParameters | Should -Be @('MinimumCpuLoadFactorPercent')
    }

    It 'warns once for a version change without adding a row, including a 2.x CurrentVersion object' {
        $prior.PSObject.Properties.Remove('CatalogVersion')
        $prior | Add-Member CurrentVersion ([pscustomobject]@{ Major = 2; Minor = 3; Build = 0; Revision = -1 })
        $warnings = @()
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningAction SilentlyContinue -WarningVariable warnings)
        $delta | Should -BeNullOrEmpty
        $warnings | Should -HaveCount 1
        $warnings[0].Message | Should -Match 'Maester.*2\.3\.0.*3\.0\.0'
    }

    It 'keeps only test rows when the Maester version and a verdict both change' {
        $new.CatalogVersion = '3.1.0'
        $new.Tests[0].Result = 'Failed'
        $warnings = @()
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningAction SilentlyContinue -WarningVariable warnings)
        $delta | Should -HaveCount 1
        $delta[0].Id | Should -Be 'MT.1157'
        $delta[0].PriorState | Should -Be 'Passed'
        $delta[0].NewState | Should -Be 'Failed'
        $warnings | Should -HaveCount 1
        $warnings[0].Message | Should -Match 'Maester.*3\.0\.0.*3\.1\.0'
    }

    It 'does not warn for an unchanged version in different report formats' {
        $prior.PSObject.Properties.Remove('CatalogVersion')
        $prior | Add-Member CurrentVersion ([pscustomobject]@{ Major = 3; Minor = 0; Build = 0; Revision = -1 })
        Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningAction Stop | Should -BeNullOrEmpty
    }

    It 'warns when a parameter cannot be compared and still reports the observed state change' {
        $new.Tests[0].Parameters[0].Value = '[redacted]'
        $new.Tests[0].Result = 'Skipped'
        $warnings = @()
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningVariable warnings -WarningAction SilentlyContinue)
        $delta[0].NewState | Should -Be 'Skipped'
        $delta[0].ChangedParameters | Should -BeNullOrEmpty
        ($warnings -join ' ') | Should -Match 'parameter'
    }

    It 'reports removals when the new report has no tests and a zero TotalCount' {
        $new.Tests = @()
        $new | Add-Member TotalCount 0
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 1
        $delta[0].Id | Should -Be 'MT.1157'
        $delta[0].PriorState | Should -Be 'Passed'
        $delta[0].NewState | Should -BeNullOrEmpty
    }

    It 'rejects an empty test collection with a nonzero TotalCount' {
        $new.Tests = @()
        $new | Add-Member TotalCount 1
        { Compare-MtTestResult -PriorTest $prior -NewTest $new } | Should -Throw '*TotalCount*'
    }

    It 'rejects a missing Tests property' {
        $new.PSObject.Properties.Remove('Tests')
        { Compare-MtTestResult -PriorTest $prior -NewTest $new } | Should -Throw '*Tests*'
    }

    It 'reports only the test whose pack version changed' {
        $prior.Tests[0] | Add-Member Package ([pscustomobject]@{ Version = '1.0' })
        $new.Tests[0] | Add-Member Package ([pscustomobject]@{ Version = '1.1' })
        $delta = @(Compare-MtTestResult -PriorTest $prior -NewTest $new)
        $delta | Should -HaveCount 1
        $delta[0].Id | Should -Be 'MT.1157'
        $delta[0].PSObject.Properties.Name | Should -BeExactly @('Name', 'PriorState', 'NewState', 'Id', 'ChangedParameters', 'PriorPackVersion', 'NewPackVersion')
        $delta[0].PriorPackVersion | Should -Be '1.0'
        $delta[0].NewPackVersion | Should -Be '1.1'
    }

    It 'distinguishes an explicit null value from a missing field or a false value' {
        $prior.Tests[0].Parameters[0].Value = $null
        $new.Tests[0].Parameters[0].Value = $false
        (Compare-MtTestResult -PriorTest $prior -NewTest $new).ChangedParameters | Should -Be @('MinimumCpuLoadFactorPercent')

        $new.Tests[0].Parameters[0].PSObject.Properties.Remove('Value')
        $warnings = @()
        Compare-MtTestResult -PriorTest $prior -NewTest $new -WarningAction SilentlyContinue -WarningVariable warnings | Should -BeNullOrEmpty
        ($warnings -join ' ') | Should -Match 'malformed'
    }

    It 'rejects rows with no result and reports that do not contain the declared number of tests' {
        $new.Tests[0].Result = $null
        { Compare-MtTestResult -PriorTest $prior -NewTest $new } | Should -Throw '*result*'
        $new.Tests[0].Result = 'Passed'
        $new | Add-Member TotalCount 2
        { Compare-MtTestResult -PriorTest $prior -NewTest $new } | Should -Throw '*TotalCount*'
    }
}
