# Show-MtBackup's checks before it opens the console browser. The browser itself is covered by MtBackupBrowser.Tests.ps1.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'Show-MtBackup' {
    BeforeEach {
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Get-MgContext { $null }
    }

    It 'needs a backup store' {
        { Show-MtBackup -Path (Join-Path $TestDrive 'missing') } | Should -Throw '*no backup store*'
    }

    It 'needs a tenant when the store holds several' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@('20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000', '20261226T020000Z_fa4efa4e-0000-4000-8000-000000000001') }
        { Show-MtBackup -Path $TestDrive } | Should -Throw '*-TenantId*'
    }

    It 'says when the store has no backups' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@() }
        { Show-MtBackup -Path $TestDrive } | Should -Throw '*has no backups*'
    }

    It 'needs an interactive console' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@('20261226T010000Z_fa4efa4e-0000-4000-8000-000000000000') }
        # Pester's host output is captured, and a redirected or non-console host is refused before the screen is touched.
        $redirected = [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or $Host.Name -ne 'ConsoleHost'
        if (-not $redirected) { Set-ItResult -Skipped -Because 'this console is interactive' }
        { Show-MtBackup -Path $TestDrive } | Should -Throw '*interactive console*'
    }
}
