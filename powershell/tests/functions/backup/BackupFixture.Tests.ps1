# Builds the shared backup fixture (powershell/tests/fixtures/backup) and checks it with the real commands and engine:
# no mocks. Other tools that read a store (the console browser, Maester Desktop) test against the same expected.json.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:FixtureFolder = (Resolve-Path "$PSScriptRoot/../../fixtures/backup").Path
    $script:Expected = Get-Content -Raw -LiteralPath (Join-Path $script:FixtureFolder 'expected.json') | ConvertFrom-Json -AsHashtable -DateKind String
    $script:Fixture = & (Join-Path $script:FixtureFolder 'New-BackupFixtureStore.ps1') -Path (Join-Path $TestDrive 'store')
    $script:StorePath = $script:Fixture.Path
    $script:Ids = $script:Fixture.SnapshotIds
    $script:Tenant = 'c0a7e1f2-5b6d-4e8a-9f10-2b3c4d5e6f70'
    $script:MfaPolicy = 'c0a7e1f2-0000-4000-8000-000000000065'
}

Describe 'Backup fixture store' {
    It 'is deterministic: the same snapshot IDs, object hashes and results as expected.json' {
        $script:Ids | Should -Be @($script:Expected.snapshots.snapshotId)
        $script:Ids[0] | Should -Be "20261201T021000Z_$($script:Tenant)"
        $script:Ids[-1] | Should -Be "20261214T021000Z_$($script:Tenant)"

        $actual = & (Join-Path $script:FixtureFolder 'Get-BackupFixtureResult.ps1') -Path $script:StorePath
        $actualJson = [Maester.Engine.Backup.MtBackupJson]::Canonicalize(($actual | ConvertTo-Json -Depth 20))
        $expectedJson = [System.IO.File]::ReadAllText((Join-Path $script:FixtureFolder 'expected.json'))
        $actualJson | Should -BeExactly $expectedJson -Because 'expected.json is written by Update-BackupFixtureExpected.ps1; run it after changing the fixture or the engine, and review the diff'
    }

    It 'writes nothing new when it runs again over the same store' {
        $before = @(Get-ChildItem -LiteralPath $script:StorePath -Recurse -File).Count
        $again = & (Join-Path $script:FixtureFolder 'New-BackupFixtureStore.ps1') -Path $script:StorePath
        $again.SnapshotIds | Should -Be $script:Ids
        @(Get-ChildItem -LiteralPath $script:StorePath -Recurse -File).Count | Should -Be $before
    }
}

Describe 'Get-MtBackup on the fixture' {
    It 'lists 14 backups of the tenant, the newest partial' {
        $backups = @(Get-MtBackup -Path $script:StorePath)
        $backups.Count | Should -Be 14
        $backups.SnapshotId | Should -Be $script:Ids
        $backups[-1].Status | Should -Be 'partial'
        $backups[-1].TenantId | Should -Be $script:Tenant
        @($backups | Where-Object Status -NE 'partial').Count | Should -Be 0 -Because 'every backup has forbidden types'
    }

    It 'counts the objects, types and gaps of each backup as expected.json does' {
        $backups = @(Get-MtBackup -Path $script:StorePath)
        for ($i = 0; $i -lt $backups.Count; $i++) {
            $expected = $script:Expected.snapshots[$i]
            $backups[$i].Objects | Should -Be $expected.objectCount -Because "day $i"
            $backups[$i].Types | Should -Be $expected.types -Because "day $i"
            $backups[$i].Gaps | Should -Be @($expected.gaps).Count -Because "day $i"
        }
        $backups.Objects | Should -Be @(28, 28, 28, 28, 28, 29, 30, 30, 29, 29, 29, 29, 29, 29)
    }

    It 'lists the objects of one backup' {
        $objects = @(Get-MtBackup -Path $script:StorePath -SnapshotId $script:Ids[12] -Type 'entra/conditional-access-policy')
        $objects.Count | Should -Be 5
        $objects.Key | Should -Contain $script:MfaPolicy
        $expected = @($script:Expected.snapshots[12].objects | Where-Object type -EQ 'entra/conditional-access-policy')
        ($objects | Sort-Object Key).ContentHash | Should -Be ($expected | Sort-Object key).contentHash
    }
}

Describe 'Compare-MtBackup on the fixture' {
    It 'finds the MFA policy turned to report-only between day 11 and day 12' {
        $changes = @(Compare-MtBackup -Path $script:StorePath -From $script:Ids[11] -To $script:Ids[12])
        $mfa = @($changes | Where-Object Key -EQ $script:MfaPolicy)
        $mfa.Count | Should -Be 1
        $mfa[0].Change | Should -Be 'Changed'
        $mfa[0].Name | Should -Be 'Require MFA for all users'
        @($mfa[0].Paths) | Should -Be @('state')

        $later = Get-MtBackupObject -Path $script:StorePath -SnapshotId $script:Ids[12] -Type 'entra/conditional-access-policy' -Key $script:MfaPolicy
        $earlier = Get-MtBackupObject -Path $script:StorePath -SnapshotId $script:Ids[11] -Type 'entra/conditional-access-policy' -Key $script:MfaPolicy
        $later.Object.state | Should -Be 'enabledForReportingButNotEnforced'
        $earlier.Object.state | Should -Be 'enabled'
    }

    It 'reports the changes expected.json lists for every pair of consecutive days' {
        foreach ($pair in $script:Expected.changes) {
            $changes = @(Compare-MtBackup -Path $script:StorePath -From $pair.from -To $pair.to)
            $actual = @($changes | ForEach-Object { "$($_.Type)|$($_.Key)|$($_.Change)|$(@($_.Paths) -join ',')" })
            $expected = @($pair.changes | ForEach-Object { "$($_.type)|$($_.key)|$($_.change)|$(@($_.paths) -join ',')" })
            $actual | Should -Be $expected -Because "day $($pair.fromDay) to day $($pair.toDay)"
        }
    }

    It 'finds the removed named location, the added policies and the relaxed settings' {
        $removed = @(Compare-MtBackup -Path $script:StorePath -From $script:Ids[7] -To $script:Ids[8] | Where-Object Change -EQ 'Removed')
        $removed.Name | Should -Be 'Old Melbourne office'
        $added = @(Compare-MtBackup -Path $script:StorePath -From $script:Ids[5] -To $script:Ids[6] | Where-Object Change -EQ 'Added')
        $added.Name | Should -Be 'Require phishing-resistant MFA for admins'
        $sharing = @(Compare-MtBackup -Path $script:StorePath -From $script:Ids[12] -To $script:Ids[13] | Where-Object Type -EQ 'sharepoint/sharepoint-settings')
        @($sharing.Paths) | Should -Be @('sharingCapability')
    }
}

Describe 'Gaps in the fixture' {
    It 'records the forbidden and not licensed types in every backup' {
        foreach ($snapshot in $script:Expected.snapshots) {
            $reasons = @{}
            foreach ($gap in $snapshot.gaps) { $reasons[$gap.type] = $gap.reason }
            $reasons['entra/role-eligibility-schedule'] | Should -Be 'forbidden'
            $reasons['entra/role-assignment-schedule'] | Should -Be 'forbidden'
            $reasons['defender/custom-detection-rule'] | Should -Be 'forbidden'
            $reasons['intune/cloud-provisioning-policy-windows365'] | Should -Be 'notLicensed'
            $reasons['intune/azure-network-connection-windows365'] | Should -Be 'notLicensed'
            $reasons['global-secure-access/filtering-policy'] | Should -Be 'notLicensed'
        }
        $manifest = Get-Content -Raw -LiteralPath (Join-Path $script:StorePath "snapshots/$($script:Ids[-1]).json") | ConvertFrom-Json
        @($manifest.gaps).Count | Should -Be 6
        ($manifest.types | Where-Object type -EQ 'entra/role-eligibility-schedule').status | Should -Be 'forbidden'
        ($manifest.types | Where-Object type -EQ 'global-secure-access/filtering-policy').status | Should -Be 'notLicensed'
    }

    It 'does not report a gap that is the same in both backups as a change' {
        $changes = @(Compare-MtBackup -Path $script:StorePath -From $script:Ids[0] -To $script:Ids[-1])
        @($changes | Where-Object Change -EQ 'NotCompared').Count | Should -Be 0
        $changes.Type | Should -Not -Contain 'entra/role-eligibility-schedule'
    }
}
