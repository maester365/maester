# Backup-MtTenant -CheckpointPath: a backup that stopped is continued. The real backup store of Maester.Engine.dll, with
# Graph answered by a mock that counts the reads.
BeforeAll {
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path

    # A run whose manifest cannot be written stops with every finished type in the checkpoint and no snapshot.
    function script:Invoke-StoppedRun {
        Mock -ModuleName Maester Write-MtBackupManifest { throw 'stopped' }
        { script:Invoke-Run } | Should -Throw '*stopped*'
        Mock -ModuleName Maester Write-MtBackupManifest { $Store.WriteManifest($ManifestJson) }
        $script:Reads.Clear()
    }
    function script:Invoke-Run ([hashtable] $Extra = @{}) {
        Clear-MtGraphCache
        Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -ConsoleView None -CheckpointPath $script:Checkpoint @Extra
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Backup-MtTenant -CheckpointPath' {
    BeforeEach {
        $script:Store = Join-Path $TestDrive "store-$([guid]::NewGuid())"
        $script:Checkpoint = "$script:Store.checkpoint"
        $script:Reads = [System.Collections.Generic.List[string]]::new()
        $script:FailPolicies = $true
        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Account = 'admin@contoso.example'; ClientId = 'fa4efa4e-0000-4000-8000-00000000f001' } }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            foreach ($uri in $RelativeUri) { $script:Reads.Add($uri) }
            if ($RelativeUri.Count -gt 1) { return }
            switch -Wildcard ($RelativeUri[0]) {
                'identity/conditionalAccess/policies' {
                    if ($script:FailPolicies) { throw 'No connection could be made.' }
                    '{"id":"fa4efa4e-0000-4000-8000-00000000ca01","displayName":"First"}'
                }
                'identity/conditionalAccess/namedLocations' { '{"id":"fa4efa4e-0000-4000-8000-00000000b001","displayName":"2026-01-01T00:00:00Z"}' }
                'policies/authorizationPolicy' { '{"id":"authorizationPolicy","displayName":"Authorization Policy"}' }
                'deviceManagement/deviceConfigurations' { '{"id":"fa4efa4e-0000-4000-8000-00000000d001","displayName":"Windows"}' }
            }
        }
    }

    It 'writes no snapshot when it stops, and keeps the types it finished' {
        script:Invoke-StoppedRun
        Get-ChildItem "$script:Store/snapshots" | Should -BeNullOrEmpty
        $script:Checkpoint | Should -Exist
    }

    It 'continues: reads only the types that failed, then writes one complete snapshot and deletes the file' {
        script:Invoke-StoppedRun
        $script:FailPolicies = $false
        $events = [System.Collections.Generic.List[object]]::new()
        $summary = script:Invoke-Run @{ OnEvent = { param($e) $events.Add($e) }.GetNewClosure() }

        $script:Reads | Should -Be 'identity/conditionalAccess/policies'
        $summary.Status | Should -Be 'complete'
        $summary.Types | Should -Be 4
        $summary.Objects | Should -Be 4
        $summary.NewFiles | Should -Be 4
        $summary.TypeResults | Should -HaveCount 4
        $script:Checkpoint | Should -Not -Exist
        @(Get-ChildItem "$script:Store/snapshots") | Should -HaveCount 1
        $manifest = Get-Content $summary.ManifestPath -Raw
        ($manifest | ConvertFrom-Json).continuedAt | Should -HaveCount 1
        $manifest | Should -Match '"name": ?"2026-01-01T00:00:00Z"'
        @(Get-MtBackupObject -Path $script:Store -SnapshotId $summary.SnapshotId) | Should -HaveCount 4
        ($events | Where-Object type -EQ 'backup.started').saved | Should -Be 3
        @($events | Where-Object type -EQ 'backup.type.finished') | Should -HaveCount 4
    }

    It 'gives the same objects as a backup without a break' {
        script:Invoke-StoppedRun
        $script:FailPolicies = $false
        $continued = script:Invoke-Run
        Start-Sleep -Milliseconds 1100
        $whole = script:Invoke-Run
        $whole.ComparedTypes | Should -Be 4
        $whole.Unchanged | Should -Be 4
        $types = foreach ($run in $continued, $whole) { (Get-Content $run.ManifestPath -Raw | ConvertFrom-Json).types | ConvertTo-Json -Depth 10 }
        $types[1] | Should -Be $types[0]
        (Get-Content $whole.ManifestPath -Raw | ConvertFrom-Json).PSObject.Properties.Name | Should -Not -Contain 'continuedAt'
    }

    It 'reads a type again when the store lost one of its files' {
        script:Invoke-StoppedRun
        Get-ChildItem "$script:Store/objects" -Recurse -File | Where-Object { (Get-Content $_ -Raw) -match 'Windows' } | Remove-Item
        $script:FailPolicies = $false
        (script:Invoke-Run).Status | Should -Be 'complete'
        $script:Reads | Should -Contain 'deviceManagement/deviceConfigurations'
        $script:Reads | Should -Not -Contain 'policies/authorizationPolicy'
    }

    It 'starts again when the options changed' {
        script:Invoke-StoppedRun
        $warnings = $null
        $null = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -ConsoleView None -CheckpointPath $script:Checkpoint -Service entra -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings -join '' | Should -Match 'starts from its first type.*the options'
        $script:Reads | Should -Contain 'policies/authorizationPolicy'
    }

    It 'starts again when the snapshots cannot be listed, because a newer one could be missed' {
        script:Invoke-StoppedRun
        Mock -ModuleName Maester Get-MtBackupSnapshot { throw 'denied' }
        $warnings = $null
        $null = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -ConsoleView None -CheckpointPath $script:Checkpoint -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings -join '' | Should -Match 'could not be listed'
        $script:Reads | Should -Contain 'policies/authorizationPolicy'
    }

    It 'reads a type again when its service is connected as another account' {
        Mock -ModuleName Maester Get-MtCheckpointConnection { "$script:Account" }
        $script:Account = 'first'
        script:Invoke-StoppedRun
        $script:FailPolicies = $false
        $script:Account = 'second'
        (script:Invoke-Run).Status | Should -Be 'complete'
        $script:Reads | Should -Contain 'policies/authorizationPolicy'
        $script:Reads | Should -Contain 'deviceManagement/deviceConfigurations'
    }

    It 'says which snapshot a saved incremental read started from' {
        script:Invoke-StoppedRun
        Mock -ModuleName Maester Start-MtBackupViewType {}
        & (Get-Module Maester) {
            param($file)
            $lines = Get-Content $file
            $lines = foreach ($line in $lines) {
                $item = $line | ConvertFrom-Json
                if ($item.id -eq 'entra/authorization-policy') {
                    $value = [System.Management.Automation.PSSerializer]::Deserialize([string]$item.value)
                    $value.Result.Read = 'incremental'
                    $value.Record.delta = @{ read = 'incremental'; from = 'the-snapshot' }
                    $item.value = [System.Management.Automation.PSSerializer]::Serialize($value, 20)
                }
                $item | ConvertTo-Json -Compress -Depth 5
            }
            [System.IO.File]::WriteAllText($file, ($lines -join "`n") + "`n")
        } $script:Checkpoint
        $script:FailPolicies = $false
        $null = script:Invoke-Run
        Should -Invoke -ModuleName Maester Start-MtBackupViewType -ParameterFilter { $Read -eq 'incremental' -and $From -eq 'the-snapshot' } -Times 1 -Exactly
    }

    It 'starts again when the store has a newer snapshot, so older objects never become the latest' {
        script:Invoke-StoppedRun
        $null = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -ConsoleView None
        $script:Reads.Clear()
        $warnings = $null
        $null = Backup-MtTenant -Path $script:Store -CataloguePath $script:CataloguePath -ConsoleView None -CheckpointPath $script:Checkpoint -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings -join '' | Should -Match 'newer snapshot'
        $script:Reads | Should -Contain 'policies/authorizationPolicy'
    }
}
