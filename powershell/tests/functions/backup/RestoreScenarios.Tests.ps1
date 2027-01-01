# The offline restore evals: every scenario under powershell/tests/fixtures/restore/<service>/<type>/<scenario>/ runs
# New-MtRestorePlan and Invoke-MtRestore against an emulated tenant (Enable-MtGraphFixture -Mode Emulate) that remembers
# writes. A scenario holds:
#   scenario.json           the eval (R1...), what it checks, the connection, the objects to restore (each with the
#                           properties to put back, when only some are chosen) and the options
#   backup.json             the objects as backed up (type, key, object)
#   live.json               the tenant before the restore: objects, objects in the recycle bin, faults
#   expected-plan.json      the plan's steps in order (type, key, action) and each step's status after the run
#   expected-requests.json  the writes the run sends, in order (method, path, body)
#   expected-after.json     optional: properties objects must have afterwards ("deleted": true for one in the recycle bin)
# Every scenario also checks that planning sends no write (R8) and, after a run that succeeded, that a second plan
# has nothing to write (R6). The coverage test checks each recipe has a scenario for each eval its operations need.
BeforeDiscovery {
    $root = Join-Path -Path $PSScriptRoot -ChildPath '../../fixtures/restore'
    $script:Scenarios = foreach ($file in Get-ChildItem -Path $root -Filter scenario.json -Recurse -File | Sort-Object FullName) {
        $folder = $file.Directory
        @{ Name = "$($folder.Parent.Parent.Name)/$($folder.Parent.Name)/$($folder.Name)"; Folder = $folder.FullName }
    }
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:FixtureRoot = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '../../fixtures/restore')).Path

    function Read-ScenarioJson([string] $Folder, [string] $Name) {
        $file = Join-Path -Path $Folder -ChildPath $Name
        if (Test-Path -LiteralPath $file -PathType Leaf) { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -Depth 50 } else { $null }
    }

    # The backup store, with one snapshot of the objects in backup.json, and the catalogue's volatile properties.
    function Write-ScenarioSnapshot([string] $Root, [string] $TenantId, [object[]] $Objects) {
        $store = [Maester.Engine.Backup.MtBackupStore]::Open($Root)
        $catalogue = @{}
        foreach ($entry in (& (Get-Module Maester) { Get-MtBackupCatalogue })) { $catalogue[[string]$entry.type] = $entry }
        $id = "20261201T010000Z_$TenantId"
        $types = foreach ($group in ($Objects | Group-Object -Property type)) {
            $entry = $catalogue[$group.Name]
            $refs = foreach ($o in $group.Group) {
                $name = if ($o.object.displayName) { [string]$o.object.displayName } else { [string]$o.key }
                $store.WriteObject($group.Name, [string]$entry.source.apiVersion, [string]$entry.source.path, [string]$o.key, $name,
                    ($o.object | ConvertTo-Json -Depth 50 -Compress), [string[]]@($entry.volatile))
            }
            [ordered]@{ type = $group.Name; status = 'complete'; count = @($refs).Count
                objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } })
            }
        }
        $null = $store.WriteManifest(([ordered]@{ formatVersion = '1.0.0'; snapshotId = $id; tenantId = $TenantId; startedAt = '2026-12-01T01:00:00Z'
                    completedAt = '2026-12-01T01:01:00Z'; maesterVersion = '3.1.0'; status = 'partial'; types = @($types); gaps = @()
                } | ConvertTo-Json -Depth 20))
    }

    # JSON text with its object keys sorted, so two bodies compare equal whatever order their properties are in.
    function ConvertTo-SortedJson($Value) {
        $sort = {
            param($node)
            if ($node -is [System.Collections.IDictionary]) {
                $o = [ordered]@{}
                foreach ($k in ($node.Keys | Sort-Object -CaseSensitive)) { $o[$k] = & $sort $node[$k] }
                return $o
            }
            if ($node -is [System.Collections.IList]) { return , @($node | ForEach-Object { & $sort $_ }) }
            return $node
        }
        $data = if ($Value -is [string]) { if ([string]::IsNullOrWhiteSpace($Value)) { return '' } else { $Value | ConvertFrom-Json -AsHashtable -Depth 50 -NoEnumerate } } else { ConvertTo-Json -InputObject $Value -Depth 50 -Compress | ConvertFrom-Json -AsHashtable -Depth 50 -NoEnumerate }
        ConvertTo-Json -InputObject (& $sort $data) -Depth 50 -Compress
    }

    function New-ScenarioPlan([string] $Root, $Scenario) {
        $parameters = @{ Path = $Root; Confirm = $false; InformationAction = 'SilentlyContinue' }
        if ($Scenario.options.includeDependencies) { $parameters.IncludeDependencies = $true }
        if ($Scenario.options.removeAdded) { $parameters.RemoveAdded = $true }
        if ($Scenario.options.map) {
            $map = @{}
            foreach ($p in $Scenario.options.map.PSObject.Properties) { $map[$p.Name] = [string]$p.Value }
            $parameters.Map = $map
        }
        @($Scenario.targets | ForEach-Object { [pscustomobject]@{ Type = [string]$_.type; Key = [string[]]@([string]$_.key); Property = [string[]]@($_.properties | Where-Object { $_ }) } } | New-MtRestorePlan @parameters)
    }

    function Get-EmulatorWrite {
        @((Get-MtGraphFixtureStatus).Requests | Where-Object IsWrite)
    }
}

Describe 'Offline restore eval <Name>' -ForEach $script:Scenarios {
    BeforeAll {
        $script:Scenario = Read-ScenarioJson $Folder 'scenario.json'
        $script:Backup = @(Read-ScenarioJson $Folder 'backup.json')
        $script:ExpectedPlan = @(Read-ScenarioJson $Folder 'expected-plan.json')
        $script:ExpectedRequests = Read-ScenarioJson $Folder 'expected-requests.json'
        $script:ExpectedAfter = Read-ScenarioJson $Folder 'expected-after.json'
        $script:Store = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $null = New-Item -Path $script:Store -ItemType Directory
        Write-ScenarioSnapshot -Root $script:Store -TenantId $script:Scenario.context.tenantId -Objects $script:Backup
        $null = Enable-MtGraphFixture -Mode Emulate -Path (Split-Path -Path $Folder -Parent) -Scenario (Split-Path -Path $Folder -Leaf)

        $script:Rows = New-ScenarioPlan -Root $script:Store -Scenario $script:Scenario
        $script:WritesWhilePlanning = @(Get-EmulatorWrite).Count
        $script:Results = @()
        $planId = @($script:Rows | Select-Object -ExpandProperty PlanId -Unique)[0]
        if ($script:Scenario.apply -and @($script:Rows | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' }).Count) {
            $script:Results = @(Invoke-MtRestore -Path $script:Store -PlanId $planId -VerifySeconds 1 -Confirm:$false -InformationAction SilentlyContinue -WarningAction SilentlyContinue)
        }
        $script:Writes = @(Get-EmulatorWrite)
        $script:Emulator = & (Get-Module Maester) { $__MtSession.GraphFixture.Emulator }
        $script:Missing = @((Get-MtGraphFixtureStatus).Missing)
        if ($env:MAESTER_RESTORE_EVAL_DUMP) {
            # Writes what the run did, to review it before turning it into expected-*.json.
            [ordered]@{
                plan     = @($script:Rows | ForEach-Object { [ordered]@{ type = $_.Type; key = $_.Key; action = $_.Action; reason = $_.Reason } })
                results  = @($script:Results | ForEach-Object { [ordered]@{ step = $_.StepId; status = $_.Status; message = $_.Message } })
                requests = @($script:Writes | ForEach-Object { [ordered]@{ method = $_.Method; path = $_.Path; status = $_.Status; body = if ($_.Body) { $_.Body | ConvertFrom-Json } else { $null } } })
                missing  = @($script:Missing | ForEach-Object Key)
            } | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath (Join-Path -Path $env:MAESTER_RESTORE_EVAL_DUMP -ChildPath (($Name -replace '/', '_') + '.json'))
        }
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    It 'plans the expected steps' {
        $actual = @($script:Rows | ForEach-Object { '{0} {1} {2}' -f $_.Type, $_.Key, $_.Action })
        $expected = @($script:ExpectedPlan | ForEach-Object { '{0} {1} {2}' -f $_.type, $_.key, $_.action })
        $actual | Should -Be $expected
    }

    It 'sends no write while planning (R8)' {
        $script:WritesWhilePlanning | Should -Be 0
    }

    It 'gives each step the expected status' {
        $status = @{}
        foreach ($r in $script:Results) { $status[$r.StepId] = $r.Status }
        $actual = @($script:Rows | ForEach-Object { if ($status.ContainsKey($_.StepId)) { $status[$_.StepId] } elseif ($_.Action -eq 'noChange') { 'noChange' } else { 'skipped' } })
        $actual | Should -Be @($script:ExpectedPlan | ForEach-Object status)
    }

    It 'sends the expected writes, in order' {
        $actual = @($script:Writes | ForEach-Object { '{0} {1} {2} {3}' -f $_.Method, $_.Path, $_.Status, (ConvertTo-SortedJson $_.Body) })
        $expected = @($script:ExpectedRequests | Where-Object { $_ } | ForEach-Object { '{0} {1} {2} {3}' -f $_.method, $_.path, $_.status, (ConvertTo-SortedJson $_.body) })
        $actual | Should -Be $expected
    }

    It 'leaves the tenant in the expected state' {
        if ($null -eq $script:ExpectedAfter) {
            Set-ItResult -Skipped -Because 'the scenario has no expected-after.json'
            return
        }
        foreach ($item in @($script:ExpectedAfter)) {
            if ($item.deleted) {
                $script:Emulator.IsDeleted($item.type, $item.key) | Should -BeTrue -Because "$($item.type) $($item.key) should be in the recycle bin"
                continue
            }
            $json = $script:Emulator.GetObject($item.type, $item.key)
            $json | Should -Not -BeNullOrEmpty -Because "$($item.type) $($item.key) should be in the tenant"
            $live = $json | ConvertFrom-Json -AsHashtable -Depth 50
            foreach ($p in $item.object.PSObject.Properties) {
                $actualValue = ConvertTo-Json -InputObject $live[$p.Name] -Depth 50 -Compress
                $expectedValue = ConvertTo-Json -InputObject $p.Value -Depth 50 -Compress
                (ConvertTo-SortedJson $actualValue) | Should -Be (ConvertTo-SortedJson $expectedValue) -Because "$($item.type) $($item.key) property $($p.Name)"
            }
        }
    }

    It 'plans nothing to write on a second run (R6)' {
        if (-not $script:Scenario.apply -or -not @($script:Results).Count -or @($script:Results | Where-Object { $_.Status -in 'failed', 'verifyFailed' }).Count) {
            Set-ItResult -Skipped -Because 'the scenario has no run that succeeded'
            return
        }
        $again = New-ScenarioPlan -Root $script:Store -Scenario $script:Scenario
        @($again | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' } | ForEach-Object { "$($_.Type) $($_.Key) $($_.Action)" }) | Should -BeNullOrEmpty
    }

    It 'asks the emulated tenant only for paths it knows' {
        @($script:Missing | ForEach-Object Key) | Should -BeNullOrEmpty
    }
}

Describe 'Offline restore eval coverage' {
    It 'gives every restore recipe a scenario for each eval its operations need' {
        $recipes = & (Get-Module Maester) { Get-MtRestoreRecipe }
        $missing = foreach ($recipe in $recipes.Values) {
            $evals = @{}
            $folder = Join-Path -Path $script:FixtureRoot -ChildPath $recipe.Type
            foreach ($file in @(Get-ChildItem -Path $folder -Filter scenario.json -Recurse -File -ErrorAction SilentlyContinue)) {
                $evals[(Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json).eval] = $true
            }
            $needed = @('R1', 'R2', 'R7')
            if ($recipe.Supports('create') -or $recipe.Supports('undelete')) { $needed += 'R3' }
            if (@($recipe.Children).Count -or @($recipe.Collections).Count) { $needed += 'R4' }
            if (@($recipe.DependsOn).Count) { $needed += 'R5' }
            foreach ($e in $needed) { if (-not $evals.ContainsKey($e)) { "$($recipe.Type) $e" } }
        }
        @($missing) | Should -BeNullOrEmpty -Because 'each recipe needs an offline eval scenario in powershell/tests/fixtures/restore/<type>/ for each of these (website/docs/backup/restore-evals.md)'
    }
}
