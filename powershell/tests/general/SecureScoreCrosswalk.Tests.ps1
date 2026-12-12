# The Secure Score crosswalk (issue #2512): build/secure-score/secure-score-crosswalk.json records, for every
# improvement action of tests/secure-score/frameworks/secure-score.json, the built-in tests that check the same
# setting and whether each checks exactly the same thing. A test names an action in its Control only when the
# review found it the same. These tests keep the review and the Control values in step: a new action from
# build/secure-score/Update-SecureScoreFramework.ps1, a new Control value or a removed one fails here until the
# review says what the test checks.

Describe 'Secure Score crosswalk' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        $script:repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path

        $script:catalogue = @((Get-Content (Join-Path $script:repoRoot 'tests/secure-score/frameworks/secure-score.json') -Raw | ConvertFrom-Json).Requirements.Id)
        $script:review = Get-Content (Join-Path $script:repoRoot 'build/secure-score/secure-score-crosswalk.json') -Raw | ConvertFrom-Json
        $script:entries = @(foreach ($action in $script:review.Actions) {
                foreach ($test in @($action.Tests)) { [pscustomobject]@{ Action = $action.Id; Test = $test.Test; Relation = $test.Relation; Reason = $test.Reason } }
            })

        # The Control of every built-in test, by ID.
        $files = @(Get-ChildItem -Path (Join-Path $script:repoRoot 'tests') -Recurse -File -Filter 'Test.*.ps1' |
                Where-Object { $_.FullName -notmatch '[\\/]custom[\\/]' })
        $script:control = @{}
        foreach ($test in @(InModuleScope Maester -Parameters @{ Files = $files.FullName } {
                    foreach ($file in $Files) { [pscustomobject](Read-MtNativeTest -Path $file -BuiltIn) }
                })) {
            $script:control[[string]$test.Id] = @($test.Control)
        }

        # MT.1024 sets the Control of each instance, one per Entra recommendation: its instance source runs here on one
        # recommendation of each type the review names and each type its map gives an action, so a new map entry
        # without a review entry fails too.
        $mt1024 = Join-Path $script:repoRoot 'tests/maester/entra/Test.MT.1024.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($mt1024, [ref]$null, [ref]$null)
        $map = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$secureScoreAction' }, $true)
        $script:mappedTypes = @(if ($map) { $map.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $true).KeyValuePairs | ForEach-Object { $_.Item1.Value } })
        $types = @(@($script:entries | Where-Object { $_.Test -like 'MT.1024.*' } | ForEach-Object { $_.Test.Substring('MT.1024.'.Length) }) + $script:mappedTypes | Sort-Object -Unique)
        $script:recommendations = @(foreach ($type in $types) { @{ id = "00000000-0000-0000-0000-000000000000_$type"; displayName = $type; priority = 'medium'; recommendationType = $type } })
        Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = $script:recommendations } } -ParameterFilter { $RelativeUri -like 'directory/recommendations*' }
        $instances = @(InModuleScope Maester -Parameters @{ File = (Join-Path $script:repoRoot 'tests/maester/entra/Test.MT.1024.ps1') } {
                . $File
                Get-MtEntraRecommendationInstance
            })
        foreach ($instance in $instances) {
            $script:control["MT.1024.$($instance.Id)"] = @(if ($instance.PSObject.Properties['Control']) { $instance.Control })
        }
    }

    It 'Reads the recommendation types MT.1024 maps to an action' {
        $script:mappedTypes | Should -Not -BeNullOrEmpty -Because 'Test.MT.1024.ps1 maps recommendation types to actions in $secureScoreAction'
    }

    It 'Reviews every improvement action of the catalogue, once and in its order' {
        @($script:review.Actions.Id) | Should -Be $script:catalogue -Because 'an action that Update-SecureScoreFramework.ps1 adds needs a review entry, and a retired one needs its entry removed'
    }

    It 'Names only built-in tests and MT.1024 instances' {
        @($script:entries | Where-Object { -not $script:control.ContainsKey($_.Test) } | ForEach-Object { "$($_.Action): $($_.Test)" }) | Should -BeNullOrEmpty
    }

    It 'Gives each test a relation and a reason' {
        @($script:entries | Where-Object { $_.Relation -cnotin 'Same', 'Broader', 'Narrower' -or [string]::IsNullOrWhiteSpace($_.Reason) } | ForEach-Object { "$($_.Action): $($_.Test)" }) | Should -BeNullOrEmpty
    }

    It 'Maps every test the review found the same' {
        $offenders = foreach ($entry in @($script:entries | Where-Object Relation -CEQ 'Same')) {
            if (@($script:control[$entry.Test]) -cnotcontains "secure-score:$($entry.Action)") { "$($entry.Test) should name secure-score:$($entry.Action)" }
        }
        @($offenders) | Should -BeNullOrEmpty
    }

    It 'Maps no test the review found broader or narrower' {
        $offenders = foreach ($entry in @($script:entries | Where-Object Relation -CNE 'Same')) {
            if (@($script:control[$entry.Test]) -ccontains "secure-score:$($entry.Action)") { "$($entry.Test) names secure-score:$($entry.Action), which it checks $($entry.Relation.ToLower())" }
        }
        @($offenders) | Should -BeNullOrEmpty
    }

    It 'Has a review entry for every test that names an action' {
        $same = @($script:entries | Where-Object Relation -CEQ 'Same' | ForEach-Object { "$($_.Test)|$($_.Action)" })
        $offenders = foreach ($id in $script:control.Keys) {
            foreach ($value in @($script:control[$id] | Where-Object { $_ -clike 'secure-score:*' })) {
                $action = $value.Substring('secure-score:'.Length)
                if ("$id|$action" -cnotin $same) { "$id names $value without a Same entry in the review" }
            }
        }
        @($offenders | Sort-Object) | Should -BeNullOrEmpty
    }
}
