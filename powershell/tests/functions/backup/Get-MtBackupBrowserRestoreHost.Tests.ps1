# The host Show-MtBackup restores through: its plan and run functions call New-MtRestorePlan and Invoke-MtRestore,
# here against an emulated tenant (the offline restore eval r2-chosen-properties), as the console browser calls them.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:Folder = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '../../fixtures/restore/entra/conditional-access-policy/r2-chosen-properties')).Path
    $script:Scenario = Get-Content -LiteralPath (Join-Path $script:Folder 'scenario.json') -Raw | ConvertFrom-Json
    $script:Tenant = [string]$script:Scenario.context.tenantId
    $script:SnapshotId = "20261201T010000Z_$($script:Tenant)"

    # One snapshot holding the scenario's backup.json, as the offline restore evals write it.
    $script:Root = Join-Path -Path $TestDrive -ChildPath 'store'
    $null = New-Item -Path $script:Root -ItemType Directory
    $store = [Maester.Engine.Backup.MtBackupStore]::Open($script:Root)
    $catalogue = @{}
    foreach ($entry in (& (Get-Module Maester) { Get-MtBackupCatalogue })) { $catalogue[[string]$entry.type] = $entry }
    $objects = Get-Content -LiteralPath (Join-Path $script:Folder 'backup.json') -Raw | ConvertFrom-Json
    $types = foreach ($group in ($objects | Group-Object -Property type)) {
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
    $null = $store.WriteManifest(([ordered]@{ formatVersion = '1.0.0'; snapshotId = $script:SnapshotId; tenantId = $script:Tenant; startedAt = '2026-12-01T01:00:00Z'
                completedAt = '2026-12-01T01:01:00Z'; maesterVersion = '3.1.0'; status = 'partial'; types = @($types); gaps = @()
            } | ConvertTo-Json -Depth 20))
    $null = Enable-MtGraphFixture -Mode Emulate -Path (Split-Path -Path $script:Folder -Parent) -Scenario (Split-Path -Path $script:Folder -Leaf)
}

AfterAll {
    $null = Disable-MtGraphFixture
}

Describe 'Get-MtBackupBrowserRestoreHost' {
    BeforeAll {
        $script:RestoreHost = & (Get-Module Maester) { param($root) Get-MtBackupBrowserRestoreHost -Root $root } $script:Root
    }

    It 'knows the connected tenant, the types with a recipe and the catalogue''s restore hints' {
        $script:RestoreHost.ConnectedTenantId | Should -Be $script:Tenant
        $script:RestoreHost.StorePath | Should -Be $script:Root
        $script:RestoreHost.RecipeTypes.Contains('entra/conditional-access-policy') | Should -BeTrue
        $script:RestoreHost.RestoreHints.Count | Should -BeGreaterThan 0
    }

    It 'plans only the chosen properties without writing, then restores them and reads them back' {
        $request = [Maester.Engine.Backup.Browser.MtBrowserRestoreRequest]::new()
        $request.SnapshotId = $script:SnapshotId
        $request.Targets = [Maester.Engine.Backup.Restore.MtRestoreTarget[]]@(
            [Maester.Engine.Backup.Restore.MtRestoreTarget]::new('entra/conditional-access-policy', 'fa4efa4e-0000-4000-8000-00000000c001', [string[]]@('conditions.users.excludeGroups')))
        $plan = $script:RestoreHost.Plan.Invoke($request)
        @((Get-MtGraphFixtureStatus).Requests | Where-Object IsWrite).Count | Should -Be 0
        $plan.Steps.Count | Should -Be 1
        $plan.Steps[0].Action | Should -Be 'update'
        $plan.Steps[0].Only | Should -Be @('conditions.users.excludeGroups')
        Test-Path -LiteralPath (Join-Path $script:Root "restores/$($plan.PlanId)/plan.json") | Should -BeTrue

        $results = $script:RestoreHost.Run.Invoke($plan.PlanId)
        @($results).Count | Should -Be 1
        $results[0].Status | Should -Be 'verified'
        $writes = @((Get-MtGraphFixtureStatus).Requests | Where-Object IsWrite)
        $writes.Count | Should -Be 1
        $writes[0].Method | Should -Be 'PATCH'
        ($writes[0].Body | ConvertFrom-Json).PSObject.Properties.Name | Should -Be @('conditions')
    }
}
