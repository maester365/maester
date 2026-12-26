# Invoke-Maester -Backup, with Backup-MtTenant mocked.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue

    $script:Folder = Join-Path $TestDrive 'tests'
    $null = New-Item -ItemType Directory -Path $script:Folder -Force
    @'
function Test-CONTOSOBackup1 {
    [MaesterTest(Id = 'CONTOSO.BACKUP.1', Title = 'A test that reads nothing', Severity = 'High', Service = 'None')]
    [CmdletBinding()]
    param()
    Add-MtTestResultDetail -Result 'ok'
    $true
}
'@ | Set-Content (Join-Path $script:Folder 'Test.CONTOSO.BACKUP.1.ps1')
    "A test that reads nothing.`n`n<!--- Results --->`n%TestResult%" | Set-Content (Join-Path $script:Folder 'Test.CONTOSO.BACKUP.1.md')

    function Invoke-BackupRun {
        [CmdletBinding()]
        param([hashtable] $Extra = @{})
        $parameters = @{
            Path = $script:Folder; SkipBuiltIn = $true; NonInteractive = $true; DisableTelemetry = $true; SkipVersionCheck = $true
            OutputFolder = (Join-Path $TestDrive 'out'); PassThru = $true; OutputMode = 'Plain'
        }
        foreach ($key in $Extra.Keys) { $parameters[$key] = $Extra[$key] }
        Invoke-Maester @parameters 6>$null
    }
}

Describe 'Invoke-Maester -Backup' {
    BeforeEach {
        Mock -ModuleName Maester Backup-MtTenant {
            [pscustomobject]@{ SnapshotId = '20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000'; Status = 'complete'; Objects = 3; Gaps = @(); Path = $Path }
        }
    }

    It 'does not back up without -Backup' {
        $result = Invoke-BackupRun
        $result.TotalCount | Should -Be 1
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 0 -Exactly
    }

    It 'backs up after the tests, to -BackupPath, and returns only the results' {
        $store = Join-Path $TestDrive 'store'
        $output = @(Invoke-BackupRun -Extra @{ Backup = $true; BackupPath = $store })
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 1 -Exactly -ParameterFilter { $Path -eq $store }
        $output.Count | Should -Be 1
        $output[0].TotalCount | Should -Be 1
        $output[0].Tests[0].Result | Should -Be 'Passed'
    }

    It 'uses ./maester-backup by default, without the directory tier' {
        $null = Invoke-BackupRun -Extra @{ Backup = $true }
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 1 -Exactly -ParameterFilter { $Path -eq './maester-backup' -and -not $All -and -not $Type }
    }

    It 'passes -BackupAll to Backup-MtTenant as -All' {
        $null = Invoke-BackupRun -Extra @{ Backup = $true; BackupAll = $true }
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 1 -Exactly -ParameterFilter { $All -eq $true -and $Path -eq './maester-backup' }
    }

    It 'has no -BackupIncludeDirectory any more' {
        (Get-Command Invoke-Maester).Parameters.Keys | Should -Not -Contain 'BackupIncludeDirectory'
        (Get-Command Backup-MtTenant).Parameters.Keys | Should -Not -Contain 'IncludeDirectory'
    }

    It 'warns and takes no backup when -BackupAll is given without -Backup' {
        $result = Invoke-BackupRun -Extra @{ BackupAll = $true } -WarningVariable warnings -WarningAction SilentlyContinue
        $result.TotalCount | Should -Be 1
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 0 -Exactly
        ($warnings | Out-String) | Should -BeLike '*-BackupAll applies only with -Backup*'
    }

    It 'does not back up in a dry run' {
        $null = Invoke-BackupRun -Extra @{ Backup = $true; DryRun = $true }
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 0 -Exactly
    }

    It 'warns and finishes the run when the backup fails' {
        Mock -ModuleName Maester Backup-MtTenant { throw 'The backup store is locked by another run.' }
        $result = Invoke-BackupRun -Extra @{ Backup = $true; BackupPath = (Join-Path $TestDrive 'locked') } -WarningVariable warnings -WarningAction SilentlyContinue
        $result.TotalCount | Should -Be 1
        $result.Tests[0].Result | Should -Be 'Passed'
        Should -Invoke -ModuleName Maester Backup-MtTenant -Times 1 -Exactly
        ($warnings | Out-String) | Should -BeLike '*Maester Backup snapshot could not be taken*locked by another run*'
    }
}
