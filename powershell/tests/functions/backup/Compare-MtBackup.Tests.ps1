# Compare-MtBackup with the engine seam mocked.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:Tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:Ids = @("20261218T010000Z_$($script:Tenant)", "20261220T010000Z_$($script:Tenant)", "20261226T010000Z_$($script:Tenant)")
}

Describe 'Compare-MtBackup' {
    BeforeEach {
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]$script:Ids }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Compare-MtBackupSnapshot {
            [pscustomobject]@{ Type = 'entra/conditional-access-policy'; Key = 'k1'; Name = 'Block legacy'; Change = 'Changed'; Paths = @('$.state', '$.conditions.users.excludeGroups[0]') }
            [pscustomobject]@{ Type = 'entra/named-location'; Key = 'k2'; Name = 'Branch'; Change = 'Added'; Paths = $null }
        }
    }

    It 'compares the last two snapshots of the connected tenant by default' {
        $changes = @(Compare-MtBackup -Path $TestDrive)
        Should -Invoke -ModuleName Maester Compare-MtBackupSnapshot -Times 1 -Exactly -ParameterFilter { $From -eq $script:Ids[1] -and $To -eq $script:Ids[2] }
        Should -Invoke -ModuleName Maester Get-MtBackupSnapshot -ParameterFilter { $TenantId -eq 'fa4efa4e-0000-4000-8000-000000000000' }
        $changes.Count | Should -Be 2
        $changes[0].PSObject.TypeNames[0] | Should -Be 'Maester.BackupChange'
        $changes[0].Change | Should -Be 'Changed'
        $changes[0].Paths | Should -Be @('$.state', '$.conditions.users.excludeGroups[0]')
        $changes[0].From | Should -Be $script:Ids[1]
        $changes[0].To | Should -Be $script:Ids[2]
        $changes[1].Change | Should -Be 'Added'
        @($changes[1].Paths).Count | Should -Be 0
    }

    It 'compares the two snapshots it is given' {
        $null = Compare-MtBackup -Path $TestDrive -From $script:Ids[0] -To $script:Ids[2]
        Should -Invoke -ModuleName Maester Compare-MtBackupSnapshot -Times 1 -Exactly -ParameterFilter { $From -eq $script:Ids[0] -and $To -eq $script:Ids[2] }
        Should -Invoke -ModuleName Maester Get-MtBackupSnapshot -Times 0
    }

    It 'compares -To with the snapshot before it, and -From with the latest' {
        $null = Compare-MtBackup -Path $TestDrive -To $script:Ids[1]
        Should -Invoke -ModuleName Maester Compare-MtBackupSnapshot -Times 1 -Exactly -ParameterFilter { $From -eq $script:Ids[0] -and $To -eq $script:Ids[1] }
        $null = Compare-MtBackup -Path $TestDrive -From $script:Ids[0]
        Should -Invoke -ModuleName Maester Compare-MtBackupSnapshot -Times 1 -Exactly -ParameterFilter { $From -eq $script:Ids[0] -and $To -eq $script:Ids[2] }
        Should -Invoke -ModuleName Maester Get-MgContext -Times 0
    }

    It 'needs two snapshots' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@("20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000") }
        { Compare-MtBackup -Path $TestDrive } | Should -Throw '*needs two*'
    }

    It 'uses the only tenant in the store when not connected' {
        Mock -ModuleName Maester Get-MgContext { $null }
        $null = Compare-MtBackup -Path $TestDrive
        Should -Invoke -ModuleName Maester Compare-MtBackupSnapshot -Times 1 -Exactly -ParameterFilter { $From -eq $script:Ids[1] -and $To -eq $script:Ids[2] }
    }

    It 'needs a connection or snapshot ids when the store holds several tenants' {
        Mock -ModuleName Maester Get-MgContext { $null }
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]($script:Ids + '20261226T020000Z_fa4efa4e-0000-4000-8000-000000000001') }
        { Compare-MtBackup -Path $TestDrive } | Should -Throw '*-From and -To*'
    }

    It 'passes on a type that was not compared, with its two statuses' {
        Mock -ModuleName Maester Compare-MtBackupSnapshot {
            [pscustomobject]@{ Type = 'entra/named-location'; Key = ''; Name = $null; Change = 'NotCompared'; Paths = @(); FromStatus = 'complete'; ToStatus = 'forbidden'; Detail = "complete $([char]0x2192) forbidden" }
        }
        $change = Compare-MtBackup -Path $TestDrive
        $change.Change | Should -Be 'NotCompared'
        $change.Type | Should -Be 'entra/named-location'
        $change.FromStatus | Should -Be 'complete'
        $change.ToStatus | Should -Be 'forbidden'
        $change.Detail | Should -Be "complete $([char]0x2192) forbidden"
    }
}
