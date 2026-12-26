# Backup-MtTenant reads users and groups with Graph delta queries, then incrementally: the real backup store of
# Maester.Engine.dll and Graph replay of backup-delta (the delta test catalogue). Skipped while the engine that is loaded
# has no Maester.Engine.Backup types.
BeforeDiscovery {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:HasBackupEngine = [bool]('Maester.Engine.Backup.MtBackupStore' -as [type])
}

BeforeAll {
    # The console view of Backup-MtTenant as in CI: lines, never the live dashboard, even when the tests run in a terminal.
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:FixtureRoot = (Resolve-Path "$PSScriptRoot/../../fixtures/graph-replay").Path
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue-delta").Path

    # The stored objects of a type in a snapshot, by key.
    function script:Get-StoredObject ([string] $Store, [string] $SnapshotId, [string] $Type) {
        $result = @{}
        foreach ($row in @(Get-MtBackupObject -Path $Store -SnapshotId $SnapshotId -Type $Type)) { $result[$row.Key] = $row }
        $result
    }
    function script:Get-TypeRecord ([string] $ManifestPath, [string] $Type) {
        (Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json -Depth 50).types | Where-Object type -EQ $Type
    }
    # A new session for the next run: the session cache is the one thing that ties two runs together.
    function script:Invoke-Run ([string] $Store, [hashtable] $Extra = @{}) {
        Clear-MtGraphCache
        Backup-MtTenant -Path $Store -CataloguePath $script:CataloguePath -Type Users, Groups @Extra
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
    $null = Disable-MtGraphFixture
}

Describe 'Backup-MtTenant with delta queries (backup-delta)' -Skip:(-not $script:HasBackupEngine) {
    BeforeAll {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-delta'
        $script:Store = Join-Path $TestDrive 'store'
        $script:First = Invoke-Run $script:Store
        $script:Second = Invoke-Run $script:Store
        $script:Third = Invoke-Run $script:Store
        $script:Status = Get-MtGraphFixtureStatus
        $script:Ids = @{
            a1 = 'fa4efa4e-0000-4000-8000-00000000a001'; a2 = 'fa4efa4e-0000-4000-8000-00000000a002'
            a3 = 'fa4efa4e-0000-4000-8000-00000000a003'; a4 = 'fa4efa4e-0000-4000-8000-00000000a004'
            c1 = 'fa4efa4e-0000-4000-8000-000000000c01'; c2 = 'fa4efa4e-0000-4000-8000-000000000c02'
            c3 = 'fa4efa4e-0000-4000-8000-000000000c03'; c4 = 'fa4efa4e-0000-4000-8000-000000000c04'
            e1 = 'fa4efa4e-0000-4000-8000-000000000e01'
        }
    }

    It 'answers every request from the fixture set' {
        $missing = @($script:Status.Missing | ForEach-Object { "$($_.Key) ($($_.File))" }) -join '; '
        $script:Status.MissingCount | Should -Be 0 -Because "every request needs a fixture in backup-delta. Missing: $missing"
    }

    Context 'the first run, a full read' {
        It 'reads both types in full and keeps their delta links' {
            $script:First.Status | Should -Be 'complete'
            $script:First.Incremental | Should -BeNullOrEmpty
            $group = Get-TypeRecord $script:First.ManifestPath 'entra/group'
            $group.delta.read | Should -Be 'full'
            $group.delta.link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fa4efa4e-groups-1'
            $group.delta.fingerprint | Should -Match '^[0-9a-f]{64}$'
            $group.delta.baseline | Should -Not -BeNullOrEmpty
            (Get-TypeRecord $script:First.ManifestPath 'entra/user').delta.link | Should -Be 'https://graph.microsoft.com/v1.0/users/delta?$deltatoken=fa4efa4e-users-1'
        }

        It 'takes the members and owners from the delta query, added up over its pages, as sorted ids' {
            $groups = Get-StoredObject $script:Store $script:First.SnapshotId 'entra/group'
            $groups.Count | Should -Be 3
            @($groups[$script:Ids.a1].Object.members) | Should -Be @($script:Ids.c1, $script:Ids.c2, $script:Ids.c3)
            @($groups[$script:Ids.a1].Object.owners) | Should -Be @($script:Ids.c1)
            # A service principal member, which v1.0 /groups/{id}/members leaves out, and no owners.
            @($groups[$script:Ids.a2].Object.members) | Should -Be @($script:Ids.e1)
            @($groups[$script:Ids.a2].Object.owners).Count | Should -Be 0
        }

        It 'reads on its own the members of a group the delta query did not return' {
            $groups = Get-StoredObject $script:Store $script:First.SnapshotId 'entra/group'
            @($groups[$script:Ids.a3].Object.members) | Should -Be @($script:Ids.c2)
        }

        It 'stores the users as the list reads them, with the manager as an object with its id' {
            $users = Get-StoredObject $script:Store $script:First.SnapshotId 'entra/user'
            $users[$script:Ids.c1].Object.manager.id | Should -Be $script:Ids.c2
        }
    }

    Context 'the second run, incremental' {
        It 'reads both types incrementally, from the first snapshot' {
            $script:Second.Status | Should -Be 'complete'
            @($script:Second.Incremental | Sort-Object) | Should -Be @('entra/group', 'entra/user')
            $group = Get-TypeRecord $script:Second.ManifestPath 'entra/group'
            $group.delta.read | Should -Be 'incremental'
            $group.delta.from | Should -Be $script:First.SnapshotId
            $group.delta.changes | Should -Be 3
            $group.delta.link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fa4efa4e-groups-2'
            # The chain keeps the time of the full read it started from.
            $group.delta.baseline | Should -Be (Get-TypeRecord $script:First.ManifestPath 'entra/group').delta.baseline
        }

        It 'applies added, changed and removed objects and members to the previous snapshot' {
            $groups = Get-StoredObject $script:Store $script:Second.SnapshotId 'entra/group'
            @($groups.Keys | Sort-Object) | Should -Be @($script:Ids.a1, $script:Ids.a3, $script:Ids.a4)
            $groups[$script:Ids.a1].Object.displayName | Should -Be 'All employees'
            @($groups[$script:Ids.a1].Object.members) | Should -Be @($script:Ids.c1, $script:Ids.c3, $script:Ids.c4)
            @($groups[$script:Ids.a1].Object.owners) | Should -Be @($script:Ids.c1)
            # New to the snapshot: its members and owners are read on their own.
            @($groups[$script:Ids.a4].Object.members) | Should -Be @($script:Ids.c1)
            @($groups[$script:Ids.a4].Object.owners) | Should -Be @($script:Ids.c2)
        }

        It 'reuses the stored object of a group that did not change' {
            $first = Get-StoredObject $script:Store $script:First.SnapshotId 'entra/group'
            $second = Get-StoredObject $script:Store $script:Second.SnapshotId 'entra/group'
            $second[$script:Ids.a3].Sha256 | Should -Be $first[$script:Ids.a3].Sha256
        }

        It 'reads a changed user again, as the list reads it' {
            $users = Get-StoredObject $script:Store $script:Second.SnapshotId 'entra/user'
            $users.Count | Should -Be 2
            $users[$script:Ids.c1].Object.PSObject.Properties.Name | Should -Not -Contain 'manager'
        }

        It 'compares with the first snapshot as the changes it read' {
            $changes = @(Compare-MtBackup -Path $script:Store -From $script:First.SnapshotId -To $script:Second.SnapshotId)
            @($changes | ForEach-Object { "$($_.Change) $($_.Type) $($_.Key)" } | Sort-Object) | Should -Be @(
                "Added entra/group $($script:Ids.a4)"
                "Changed entra/group $($script:Ids.a1)"
                "Changed entra/user $($script:Ids.c1)"
                "Removed entra/group $($script:Ids.a2)"
            )
        }
    }

    Context 'the third run, after the groups'' delta token expired' {
        It 'reads the groups in full and the users incrementally' {
            $script:Third.Status | Should -Be 'complete'
            @($script:Third.Incremental) | Should -Be @('entra/user')
            $group = Get-TypeRecord $script:Third.ManifestPath 'entra/group'
            $group.delta.read | Should -Be 'full'
            $group.delta.link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fa4efa4e-groups-1'
            (Get-TypeRecord $script:Third.ManifestPath 'entra/user').delta.link | Should -Be 'https://graph.microsoft.com/v1.0/users/delta?$deltatoken=fa4efa4e-users-3'
        }

        It 'stores what the full read gives, the same objects as the first run' {
            $first = Get-StoredObject $script:Store $script:First.SnapshotId 'entra/group'
            $third = Get-StoredObject $script:Store $script:Third.SnapshotId 'entra/group'
            foreach ($key in $first.Keys) { $third[$key].Sha256 | Should -Be $first[$key].Sha256 -Because $key }
        }
    }
}

Describe 'Backup-MtTenant -Full and a second run in one session (backup-delta)' -Skip:(-not $script:HasBackupEngine) {
    BeforeAll {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-delta'
        $script:Store = Join-Path $TestDrive 'full'
        $script:First = Invoke-Run $script:Store
        $script:Forced = Invoke-Run $script:Store @{ Full = $true }
        # The same session as the forced run: its cache still holds the full read.
        $script:SameSession = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -Type Users, Groups
    }

    It 'reads every type in full with -Full, though the last snapshot could be continued' {
        $script:Forced.Incremental | Should -BeNullOrEmpty
        (Get-TypeRecord $script:Forced.ManifestPath 'entra/group').delta.read | Should -Be 'full'
        (Get-TypeRecord $script:Forced.ManifestPath 'entra/group').delta.link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fa4efa4e-groups-1'
    }

    It 'reads a type in full in a session that read it already, from the session cache, and keeps no delta link' {
        $script:SameSession.Incremental | Should -BeNullOrEmpty
        $group = Get-TypeRecord $script:SameSession.ManifestPath 'entra/group'
        $group.delta.read | Should -Be 'full'
        # The cached responses may be older than a link this run would keep, so it keeps none.
        $group.delta.PSObject.Properties.Name | Should -Not -Contain 'link'
        @(Compare-MtBackup -Path $script:Store -From $script:Forced.SnapshotId -To $script:SameSession.SnapshotId) | Should -BeNullOrEmpty
    }

    It 'reads a type in full in the next session after a run that kept no delta link' {
        $next = Invoke-Run $script:Store
        $next.Incremental | Should -BeNullOrEmpty
        (Get-TypeRecord $next.ManifestPath 'entra/group').delta.link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fa4efa4e-groups-1'
    }
}

Describe 'Backup-MtTenant after a backup read was cached in the session (backup-delta)' -Skip:(-not $script:HasBackupEngine) {
    BeforeAll {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-delta'
        $script:Store = Join-Path $TestDrive 'cached'
        $script:First = Invoke-Run $script:Store
        Clear-MtGraphCache
        # A response to a read a backup could make (the -OutputType Json shape), cached before the run by another command.
        InModuleScope Maester { $__MtSession.GraphCache['https://graph.microsoft.com/v1.0/users/fa4efa4e-0000-4000-8000-000000000c01?$select=id_[Json]_{fa4efa4e-0000-4000-8000-000000000000}'] = '{}' }
        $script:Cached = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -Type Users, Groups
    }

    It 'reads that type in full and keeps no delta link, and reads the other type incrementally' {
        @($script:Cached.Incremental) | Should -Be @('entra/group')
        $user = Get-TypeRecord $script:Cached.ManifestPath 'entra/user'
        $user.delta.read | Should -Be 'full'
        $user.delta.PSObject.Properties.Name | Should -Not -Contain 'link'
    }
}
