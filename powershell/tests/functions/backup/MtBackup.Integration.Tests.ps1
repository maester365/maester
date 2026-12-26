# Backup-MtTenant, Get-MtBackup and Compare-MtBackup end to end, with the real backup store of Maester.Engine.dll and
# Graph replay of backup-basic. Skipped while the engine that is loaded has no Maester.Engine.Backup types.
BeforeDiscovery {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:HasBackupEngine = [bool]('Maester.Engine.Backup.MtBackupStore' -as [type])
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:FixtureRoot = (Resolve-Path "$PSScriptRoot/../../fixtures/graph-replay").Path
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
}

AfterAll {
    $null = Disable-MtGraphFixture
}

Describe 'Maester Backup with the engine store' -Skip:(-not $script:HasBackupEngine) {
    BeforeAll {
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-basic'
        $script:Store = Join-Path $TestDrive 'store'
        # Snapshot ids are named after the second the run started in: the second run waits for a free one.
        $script:First = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath
        $script:Second = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath
    }

    It 'writes a complete snapshot with every object of the test catalogue' {
        $script:First.Status | Should -Be 'complete'
        $script:First.Objects | Should -Be 6
        Test-Path -LiteralPath $script:First.ManifestPath | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Store 'maester-backup.json') | Should -BeTrue
    }

    It 'stores an unchanged object once' {
        @(Get-ChildItem -Path (Join-Path $script:Store 'objects') -Filter '*.json' -File -Recurse).Count | Should -Be 6
    }

    It 'lists both snapshots and the objects of one' {
        $snapshots = @(Get-MtBackup -Path $script:Store)
        @($snapshots.SnapshotId) | Should -Be @($script:First.SnapshotId, $script:Second.SnapshotId)
        $objects = @(Get-MtBackup -Path $script:Store -SnapshotId $script:Second.SnapshotId -Type 'intune/*')
        $objects.Count | Should -Be 2
        $objects[0].Sha256 | Should -Match '^[0-9a-f]{64}$'
    }

    It 'stores the object in its envelope' {
        $object = Get-MtBackup -Path $script:Store -SnapshotId $script:First.SnapshotId -Type 'entra/named-location'
        $envelope = InModuleScope Maester -Parameters @{ Root = $script:Store; Sha = $object.Sha256 } {
            Read-MtBackupObject -Store (Get-MtBackupStore -Path $Root) -Sha256 $Sha
        } | ConvertFrom-Json -AsHashtable
        $envelope['$maester'].type | Should -Be 'entra/named-location'
        $envelope['$maester'].key | Should -Be 'fa4efa4e-0000-4000-8000-00000000b001'
        $envelope.object.displayName | Should -Be 'Contoso offices'
    }

    It 'reads the stored objects with Get-MtBackupObject' {
        $object = Get-MtBackupObject -Path $script:Store -SnapshotId $script:First.SnapshotId -Type 'entra/named-location'
        $object.Key | Should -Be 'fa4efa4e-0000-4000-8000-00000000b001'
        $object.Object.displayName | Should -Be 'Contoso offices'
        $object.Metadata.type | Should -Be 'entra/named-location'
        $raw = Get-MtBackupObject -Path $script:Store -SnapshotId $script:First.SnapshotId -Key $object.Key -Raw
        $raw.Json | Should -BeExactly (Get-Content -LiteralPath (Join-Path $script:Store "objects/$($object.Sha256.Substring(0, 2))/$($object.Sha256).json") -Raw)
        @(Get-MtBackupObject -Path $script:Store -Type 'intune/*').Count | Should -Be 2
    }

    It 'lets the engine refuse a snapshot id that is not one' {
        { Get-MtBackupObject -Path $script:Store -SnapshotId '../../etc/passwd' } | Should -Throw '*not a valid snapshot ID*'
    }

    It 'finds no change between two snapshots of the same configuration' {
        @(Compare-MtBackup -Path $script:Store) | Should -BeNullOrEmpty
    }

    It 'gives the second of two quick runs its own snapshot id' {
        $script:Second.SnapshotId | Should -Not -Be $script:First.SnapshotId
        $script:Second.SnapshotId | Should -BeGreaterThan $script:First.SnapshotId
    }

    It 'reports a type a later run skipped as not compared, not its objects as removed' {
        $third = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -Service entra
        $changes = @(Compare-MtBackup -Path $script:Store -From $script:Second.SnapshotId -To $third.SnapshotId)
        $changes | Should -Not -BeNullOrEmpty
        $changes.Change | Should -Not -Contain 'Removed'
        @($changes | Where-Object Change -ne 'NotCompared') | Should -BeNullOrEmpty
        $changes.Type | ForEach-Object { $_ | Should -BeLike 'intune/*' }
        $changes[0].Detail | Should -Be "complete $([char]0x2192) skipped"
    }

    It 'compares a run with the directory tier and one without as not compared, never as removed objects' {
        $withDirectory = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -IncludeDirectory
        $withoutDirectory = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath
        $withDirectory.IncludeDirectory | Should -BeTrue
        $withDirectory.Objects | Should -Be 8
        $withoutDirectory.Objects | Should -Be 6
        $rows = @(Get-MtBackup -Path $script:Store | Where-Object { $_.SnapshotId -in $withDirectory.SnapshotId, $withoutDirectory.SnapshotId })
        @($rows.IncludeDirectory) | Should -Be @($true, $false)

        $changes = @(Compare-MtBackup -Path $script:Store -From $withDirectory.SnapshotId -To $withoutDirectory.SnapshotId)
        $changes.Change | Should -Not -Contain 'Removed'
        $changes.Count | Should -Be 1
        $changes[0].Change | Should -Be 'NotCompared'
        $changes[0].Type | Should -Be 'entra/group'
        $changes[0].Detail | Should -Be "complete $([char]0x2192) skipped"

        $back = @(Compare-MtBackup -Path $script:Store -From $withoutDirectory.SnapshotId -To $withDirectory.SnapshotId)
        $back.Change | Should -Not -Contain 'Added'
        $back.Count | Should -Be 1

        # Two runs with the directory tier compare object by object, and find nothing changed.
        $again = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -IncludeDirectory
        @(Compare-MtBackup -Path $script:Store -From $withDirectory.SnapshotId -To $again.SnapshotId) | Should -BeNullOrEmpty
    }
}
