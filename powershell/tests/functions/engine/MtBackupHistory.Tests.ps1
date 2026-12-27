BeforeAll {
    # Load only the engine DLL, as the other engine tests do, so these run without Maester's dependencies.
    Import-Module "$PSScriptRoot/../../../lib/Maester.Engine.dll" -Force

    $script:tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:type = 'entra/conditional-access-policy'

    # Writes one snapshot. $Objects: @{ Key; Json } written as the type's objects; $Status: the type's status.
    function Write-TestSnapshot {
        param($Store, [string] $Time, [object[]] $Objects = @(), [string] $Status = 'complete', [string] $Tenant = $script:tenant, [string] $Scope,
            [string[]] $Volatile = @('modifiedDateTime'))
        $id = "$($Time)_$Tenant"
        $refs = @(if ($Status -in 'complete', 'partial') {
                foreach ($o in $Objects) {
                    $Store.WriteObject($script:type, 'beta', '/identity/conditionalAccess/policies', $o.Key, "Policy $($o.Key)", $o.Json, [string[]]$Volatile)
                }
            })
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $id; tenantId = $Tenant
            startedAt = '2026-12-26T01:45:00Z'; completedAt = '2026-12-26T01:46:10Z'; maesterVersion = '3.1.0'; status = 'partial'
            types = @([ordered]@{
                    type = $script:type; status = $Status; count = $refs.Count
                    objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } })
                })
            gaps = @()
        }
        if ($Scope) { $manifest.types[0].scope = $Scope }
        $null = $Store.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
        $id
    }

    function New-TestStore {
        [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))))
    }

    function Get-Policy([string] $State, [string] $Modified = '2026-12-01T00:00:00Z', [string[]] $Exclude = @('a')) {
        [ordered]@{ id = 'p1'; state = $State; modifiedDateTime = $Modified; excludeUsers = $Exclude } | ConvertTo-Json -Compress
    }
}

Describe 'MtBackupHistory.GetHistory' {
    It 'keeps one version when a property became volatile between two snapshots and nothing else changed' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = '{"id":"p1","state":"enabled","version":1}' })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = '{"id":"p1","state":"enabled","version":2}' }) -Volatile @('modifiedDateTime', 'version')
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = '{"id":"p1","state":"enabled","version":3}' }) -Volatile @('modifiedDateTime', 'version')
        $s4 = Write-TestSnapshot -Store $store -Time '20261204T010000Z' -Objects @(@{ Key = 'p1'; Json = '{"id":"p1","state":"disabled","version":4}' }) -Volatile @('modifiedDateTime', 'version')

        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 2
        $history.Versions[0].SnapshotIds | Should -Be @($s1, $s2, $s3)
        $history.Versions[1].Change | Should -Be 'Changed'
        $history.Versions[1].Paths | Should -Be @('state')
        $history.Versions[1].FirstSnapshotId | Should -Be $s4
    }

    It 'groups snapshots with the same content hash into one version, whatever the volatile properties' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled' -Modified '2026-12-01T00:00:00Z') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled' -Modified '2026-12-02T00:00:00Z') })
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled') })

        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 2
        $v1, $v2 = $history.Versions
        $v1.Version | Should -Be 1
        $v1.Change | Should -Be 'Added'
        $v1.FirstSnapshotId | Should -Be $s1
        $v1.LastSnapshotId | Should -Be $s2
        $v1.SnapshotCount | Should -Be 2
        $v1.SnapshotIds | Should -Be @($s1, $s2)
        $v1.FirstSha256 | Should -Not -Be $v1.LastSha256 -Because 'only modifiedDateTime changed, which is volatile'
        $v2.Change | Should -Be 'Changed'
        $v2.Paths | Should -Be @('state')
        $v2.FirstSnapshotId | Should -Be $s3
        $v2.RemovedInSnapshotId | Should -BeNullOrEmpty
        $history.Name | Should -Be 'Policy p1'
        $history.SnapshotCount | Should -Be 3
    }

    It 'starts a new version when an earlier content hash comes back' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $null = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled') })
        $null = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 3
        $history.Versions[0].ContentHash | Should -Be $history.Versions[2].ContentHash
    }

    It 'ends a version where the object was removed, and starts afresh when it comes back' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @()
        $null = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @()
        $s4 = Write-TestSnapshot -Store $store -Time '20261204T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 2
        $history.Versions[0].RemovedInSnapshotId | Should -Be $s2
        $history.Versions[1].Change | Should -Be 'Added'
        $history.Versions[1].FirstSnapshotId | Should -Be $s4
        @($history.Versions[1].Paths).Count | Should -Be 0
    }

    It 'neither ends nor extends a version across a snapshot that did not read the type' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Status 'forbidden'
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 1
        $history.Versions[0].SnapshotIds | Should -Be @($s1, $s3)
        $history.Versions[0].RemovedInSnapshotId | Should -BeNullOrEmpty
        $history.UnreadSnapshotIds | Should -Be @($s2)
    }

    It 'does not take an object left out of a narrower scope for a removal' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Scope 'cloudOnly'
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s4 = Write-TestSnapshot -Store $store -Time '20261204T010000Z'
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 1
        $history.Versions[0].SnapshotIds | Should -Be @($s1, $s3)
        $history.Versions[0].RemovedInSnapshotId | Should -Be $s4 -Because 'a run in the same scope that leaves the object out removed it'
        $history.UnreadSnapshotIds | Should -Be @($s2)
    }

    It 'reads only the snapshots up to the one asked for' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $null = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled') })
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $null, $script:type, 'p1', $s1)
        $history.Versions.Count | Should -Be 1
        $history.SnapshotCount | Should -Be 1
        $history.TenantId | Should -Be $script:tenant
    }

    It 'returns no versions for an object no snapshot holds' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $null, $script:type, 'other', $null)
        $history.Versions.Count | Should -Be 0
        [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'other', $null).Count | Should -Be 0
    }

    It 'keeps tenants apart, and needs a tenant when the store holds several' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $null = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled') }) -Tenant 'fa4efa4e-0000-4000-8000-000000000001'
        { [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $null, $script:type, 'p1', $null) } | Should -Throw '*several tenants*'
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', $null)
        $history.Versions.Count | Should -Be 1
        { [Maester.Engine.Backup.MtBackupHistory]::GetHistory($store, $script:tenant, $script:type, 'p1', '20261202T010000Z_fa4efa4e-0000-4000-8000-000000000001') } |
            Should -Throw '*not a snapshot of tenant*'
    }
}

Describe 'MtBackupHistory.Blame' {
    It 'gives each line the snapshot where it last changed, without the volatile properties' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled' -Exclude 'a', 'b') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled' -Exclude 'a', 'b') })
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled' -Modified '2026-12-03T00:00:00Z' -Exclude 'a', 'x', 'b') })

        $lines = [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $script:tenant, $script:type, 'p1', $null)
        ($lines | ForEach-Object Text) -join "`n" | Should -BeExactly "{`n  `"excludeUsers`": [`n    `"a`",`n    `"x`",`n    `"b`"`n  ],`n  `"id`": `"p1`",`n  `"state`": `"disabled`"`n}"
        $lines.LineNumber | Should -Be (1..9)
        ($lines | Where-Object Text -Match '"x"').SnapshotId | Should -Be $s3
        ($lines | Where-Object Text -Match '"b"').SnapshotId | Should -Be $s1
        ($lines | Where-Object Text -Match 'state').SnapshotId | Should -Be $s2
        ($lines | Where-Object Text -Match 'state').Version | Should -Be 2
        ($lines | Where-Object Text -Match '"id"').SnapshotId | Should -Be $s1
        $lines.Text | Should -Not -Match 'modifiedDateTime'
    }

    It 'blames the object as it was in an earlier snapshot, and gives nothing where it was removed' {
        $store = New-TestStore
        $s1 = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'disabled') })
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @()
        $lines = [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $s1)
        ($lines | Where-Object Text -Match 'state').Text | Should -Match 'enabled'
        @($lines.SnapshotId | Sort-Object -Unique) | Should -Be @($s1)
        $latest = [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $s2)
        ($latest | Where-Object Text -Match 'state').SnapshotId | Should -Be $s2
        [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $s3).Count | Should -Be 0
    }

    It 'gives nothing for a snapshot that did not read the type, or that does not exist' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $s2 = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Status 'forbidden'
        [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $s2).Count | Should -Be 0
        [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', "20261205T010000Z_$($script:tenant)").Count | Should -Be 0
        [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $null).Count | Should -BeGreaterThan 0
    }

    It 'gives every line of an object that came back after a removal the snapshot it came back in' {
        $store = New-TestStore
        $null = Write-TestSnapshot -Store $store -Time '20261201T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $null = Write-TestSnapshot -Store $store -Time '20261202T010000Z' -Objects @()
        $s3 = Write-TestSnapshot -Store $store -Time '20261203T010000Z' -Objects @(@{ Key = 'p1'; Json = (Get-Policy -State 'enabled') })
        $lines = [Maester.Engine.Backup.MtBackupHistory]::Blame($store, $null, $script:type, 'p1', $null)
        @($lines.SnapshotId | Sort-Object -Unique) | Should -Be @($s3)
    }
}

Describe 'MtBackupHistory on the backup fixture' {
    BeforeAll {
        $script:fixture = & "$PSScriptRoot/../../fixtures/backup/New-BackupFixtureStore.ps1" -Path (Join-Path $TestDrive 'fixture')
        $script:fixtureStore = [Maester.Engine.Backup.MtBackupStore]::Open($script:fixture.Path)
        $script:ids = $script:fixture.SnapshotIds
        $script:expected = Get-Content -Raw "$PSScriptRoot/../../fixtures/backup/expected.json" | ConvertFrom-Json -AsHashtable
    }

    It 'gives the MFA policy three versions: as created, a contractor excluded on day 9, report-only on day 12' {
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($script:fixtureStore, $null, 'entra/conditional-access-policy', 'c0a7e1f2-0000-4000-8000-000000000065', $null)
        $history.Versions.Count | Should -Be 3
        $history.Versions.FirstSnapshotId | Should -Be @($script:ids[0], $script:ids[9], $script:ids[12])
        $history.Versions.LastSnapshotId | Should -Be @($script:ids[8], $script:ids[11], $script:ids[13])
        $history.Versions.SnapshotCount | Should -Be @(9, 3, 2)
        $history.Versions[1].Paths | Should -Be @('conditions.users.excludeUsers[2]')
        $history.Versions[2].Paths | Should -Be @('state')
    }

    It 'blames the MFA policy''s state line on day 12 and the contractor on day 9' {
        $lines = [Maester.Engine.Backup.MtBackupHistory]::Blame($script:fixtureStore, $null, 'entra/conditional-access-policy', 'c0a7e1f2-0000-4000-8000-000000000065', $null)
        ($lines | Where-Object Text -Match '"state"').Text | Should -Match 'enabledForReportingButNotEnforced'
        ($lines | Where-Object Text -Match '"state"').SnapshotId | Should -Be $script:ids[12]
        ($lines | Where-Object Text -Match '00000000232b').SnapshotId | Should -Be $script:ids[9]
        ($lines | Where-Object Text -Match '"displayName"').SnapshotId | Should -Be $script:ids[0]
        $lines.Text | Should -Not -Match 'modifiedDateTime|createdDateTime'
    }

    It 'shows the named location removed on day 8 and the phishing-resistant policy added on day 6' {
        $removed = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($script:fixtureStore, $null, 'entra/named-location-policy', 'c0a7e1f2-0000-4000-8000-0000000000cb', $null)
        $removed.Versions.Count | Should -Be 1
        $removed.Versions[0].LastSnapshotId | Should -Be $script:ids[7]
        $removed.Versions[0].RemovedInSnapshotId | Should -Be $script:ids[8]
        $added = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($script:fixtureStore, $null, 'entra/conditional-access-policy', 'c0a7e1f2-0000-4000-8000-000000000069', $null)
        $added.Versions[0].FirstSnapshotId | Should -Be $script:ids[6]
        $added.Versions[0].Change | Should -Be 'Added'
    }

    It 'lists every backup as unread for a forbidden type' {
        $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($script:fixtureStore, $null, 'entra/role-eligibility-schedule', '', $null)
        $history.Versions.Count | Should -Be 0
        $history.UnreadSnapshotIds | Should -Be $script:ids
    }

    It 'gives every object the history and blame expected.json lists' {
        foreach ($entry in $script:expected.histories) {
            $history = [Maester.Engine.Backup.MtBackupHistory]::GetHistory($script:fixtureStore, $null, $entry.type, $entry.key, $null)
            @($history.Versions | ForEach-Object { "$($_.Version)|$($_.ContentHash)|$($_.FirstSnapshotId)|$($_.LastSnapshotId)|$($_.Change)|$($_.RemovedInSnapshotId)" }) |
                Should -Be @($entry.versions | ForEach-Object { "$($_.version)|$($_.contentHash)|$($_.firstSnapshotId)|$($_.lastSnapshotId)|$($_.change)|$($_.removedInSnapshotId)" }) -Because "$($entry.type) $($entry.key)"
            $blame = [Maester.Engine.Backup.MtBackupHistory]::Blame($script:fixtureStore, $history)
            @($blame | ForEach-Object { "$($_.Version)|$($_.Text)" }) | Should -Be @($entry.blame | ForEach-Object { "$($_[0])|$($_[1])" }) -Because "$($entry.type) $($entry.key)"
        }
    }
}

Describe 'MtBackupHistory.MatchLines' {
    It 'keeps the longest run of common lines (Myers)' {
        $method = [Maester.Engine.Backup.MtBackupHistory].GetMethod('MatchLines', [System.Reflection.BindingFlags]'NonPublic, Static')
        $cases = @(
            @{ A = @('a', 'b', 'c', 'a', 'b', 'b', 'a'); B = @('c', 'b', 'a', 'b', 'a', 'c'); Kept = 4 }
            @{ A = @('x', 'y'); B = @('x', 'y'); Kept = 2 }
            @{ A = @(); B = @('x'); Kept = 0 }
            @{ A = @('a', 'b', 'c'); B = @('d', 'e'); Kept = 0 }
            @{ A = @('{', '1,', '2', '}'); B = @('{', '0,', '1,', '2', '}'); Kept = 4 }
        )
        # Random texts over a small alphabet, against the longest common subsequence by dynamic programming.
        $random = [System.Random]::new(3135)
        for ($r = 0; $r -lt 40; $r++) {
            $a = [string[]]@(for ($i = 0; $i -lt $random.Next(0, 25); $i++) { [string][char](97 + $random.Next(0, 4)) })
            $b = [string[]]@(for ($i = 0; $i -lt $random.Next(0, 25); $i++) { [string][char](97 + $random.Next(0, 4)) })
            $table = [int[, ]]::new($a.Count + 1, $b.Count + 1)
            for ($i = $a.Count - 1; $i -ge 0; $i--) {
                for ($j = $b.Count - 1; $j -ge 0; $j--) {
                    $table[$i, $j] = if ($a[$i] -ceq $b[$j]) { 1 + $table[($i + 1), ($j + 1)] } else { [Math]::Max($table[($i + 1), $j], $table[$i, ($j + 1)]) }
                }
            }
            $cases += @{ A = $a; B = $b; Kept = $table[0, 0] }
        }
        foreach ($case in $cases) {
            $kept = $method.Invoke($null, @([string[]]$case.A, [string[]]$case.B))
            $kept.Count | Should -Be $case.Kept
            $previous = @{ Key = -1; Value = -1 }
            foreach ($m in $kept) {
                $case.A[$m.Key] | Should -BeExactly $case.B[$m.Value]
                $m.Key | Should -BeGreaterThan $previous.Key
                $m.Value | Should -BeGreaterThan $previous.Value
                $previous = $m
            }
        }
    }
}
