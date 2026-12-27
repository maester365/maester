# Get-MtBackup with the engine seam mocked.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'Get-MtBackup' {
    BeforeEach {
        $script:Manifests = @{
            '20261220T010000Z_fa4efa4e-0000-4000-8000-000000000000' = [pscustomobject]@{
                snapshotId = '20261220T010000Z_fa4efa4e-0000-4000-8000-000000000000'; tenantId = 'fa4efa4e-0000-4000-8000-000000000000'
                startedAt = '2026-12-20T01:00:00Z'; completedAt = '2026-12-20T01:01:00Z'; status = 'partial'; maesterVersion = '3.1.0'
                types = @(
                    [pscustomobject]@{ type = 'entra/named-location'; status = 'complete'; count = 1; objects = @([pscustomobject]@{ key = 'k1'; name = 'Offices'; sha256 = 's1'; contentHash = 'h1' }) }
                    [pscustomobject]@{ type = 'intune/device-configuration'; status = 'forbidden'; count = 0; objects = @() }
                    [pscustomobject]@{ type = 'teams/meeting-policy'; status = 'skipped'; count = 0; objects = @() }
                )
                gaps = @([pscustomobject]@{ type = 'intune/device-configuration'; key = $null; reason = 'forbidden'; detail = '403' })
            }
            '20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000' = [pscustomobject]@{
                snapshotId = '20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000'; tenantId = 'fa4efa4e-0000-4000-8000-000000000000'
                startedAt = '2026-12-26T01:00:00Z'; completedAt = '2026-12-26T01:01:00Z'; status = 'complete'; maesterVersion = '3.1.0'
                types = @(
                    [pscustomobject]@{ type = 'entra/named-location'; status = 'complete'; count = 2; objects = @(
                            [pscustomobject]@{ key = 'k1'; name = 'Offices'; sha256 = 's1'; contentHash = 'h1' }
                            [pscustomobject]@{ key = 'k2'; name = 'Branch'; sha256 = 's2'; contentHash = 'h2' }) }
                    [pscustomobject]@{ type = 'intune/device-configuration'; status = 'complete'; count = 1; objects = @([pscustomobject]@{ key = 'd1'; name = 'Windows'; sha256 = 's3'; contentHash = 'h3' }) }
                )
                gaps = @()
            }
        }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@($script:Manifests.Keys | Sort-Object) }
        Mock -ModuleName Maester Read-MtBackupManifest { $script:Manifests[$SnapshotId] }
    }

    It 'lists the snapshots, oldest first, with their counts' {
        $snapshots = @(Get-MtBackup -Path $TestDrive)
        $snapshots.Count | Should -Be 2
        $snapshots[0].SnapshotId | Should -Be '20261220T010000Z_fa4efa4e-0000-4000-8000-000000000000'
        $snapshots[0].PSObject.TypeNames[0] | Should -Be 'Maester.BackupSnapshot'
        $snapshots[0].Status | Should -Be 'partial'
        $snapshots[0].Types | Should -Be 2
        $snapshots[0].Objects | Should -Be 1
        $snapshots[0].Gaps | Should -Be 1
        $snapshots[1].Objects | Should -Be 3
        $snapshots[1].Gaps | Should -Be 0
        $snapshots[1].TenantId | Should -Be 'fa4efa4e-0000-4000-8000-000000000000'
    }

    It 'passes -TenantId to the store' {
        $null = Get-MtBackup -Path $TestDrive -TenantId 'fa4efa4e-0000-4000-8000-000000000000'
        Should -Invoke -ModuleName Maester Get-MtBackupSnapshot -ParameterFilter { $TenantId -eq 'fa4efa4e-0000-4000-8000-000000000000' }
    }

    It 'lists the objects of one snapshot, filtered by type' {
        $objects = @(Get-MtBackup -Path $TestDrive -SnapshotId '20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/*')
        $objects.Count | Should -Be 2
        $objects[0].PSObject.TypeNames[0] | Should -Be 'Maester.BackupObject'
        $objects[1].Key | Should -Be 'k2'
        $objects[1].Name | Should -Be 'Branch'
        $objects[1].Sha256 | Should -Be 's2'
        $objects[1].ContentHash | Should -Be 'h2'
        $objects[1].Type | Should -Be 'entra/named-location'
    }

    It 'uses the latest snapshot for -Type without -SnapshotId' {
        $objects = @(Get-MtBackup -Path $TestDrive -Type 'intune/*')
        $objects.Count | Should -Be 1
        $objects[0].SnapshotId | Should -Be '20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000'
    }

    It 'says so when there is no store' {
        { Get-MtBackup -Path (Join-Path $TestDrive 'none') } | Should -Throw '*Backup-MtTenant*'
        Should -Invoke -ModuleName Maester Get-MtBackupStore -Times 0
    }
}
