<#
.SYNOPSIS
Writes expected.json: what the backup fixture store holds, what changes between each pair of consecutive days, and the
history and line blame of every object.

.DESCRIPTION
Builds the store with New-BackupFixtureStore.ps1 in a temporary folder, reads it with the engine
([Maester.Engine.Backup.MtBackupDiff] and [Maester.Engine.Backup.MtBackupHistory]) and writes expected.json beside this
script in canonical JSON (keys sorted, 2-space indent, LF). BackupFixture.Tests.ps1 checks the store against it, and
other tools that read a store (the console browser, Maester Desktop) test against the same file.

Run it after changing the fixture or the engine's comparison, history or blame, and review the diff of expected.json:
it shows exactly which results changed.

.EXAMPLE
./powershell/tests/fixtures/backup/Update-BackupFixtureExpected.ps1
#>
[CmdletBinding()]
param(
    # A Maester module folder whose engine builds and reads the store. Default: this repository's.
    [string] $ModulePath = (Join-Path $PSScriptRoot '../../..'),
    # Where to write the file. Default: expected.json beside this script.
    [string] $OutputPath = (Join-Path $PSScriptRoot 'expected.json')
)

$ErrorActionPreference = 'Stop'
$storePath = Join-Path ([System.IO.Path]::GetTempPath()) ('maester-backup-fixture-' + [guid]::NewGuid().ToString('n'))
try {
    $fixture = & (Join-Path $PSScriptRoot 'New-BackupFixtureStore.ps1') -Path $storePath -ModulePath $ModulePath
    $expected = & (Join-Path $PSScriptRoot 'Get-BackupFixtureResult.ps1') -Path $fixture.Path
    $json = [Maester.Engine.Backup.MtBackupJson]::Canonicalize(($expected | ConvertTo-Json -Depth 20))
    [System.IO.File]::WriteAllText($OutputPath, $json, [System.Text.UTF8Encoding]::new($false))
    Write-Verbose "Wrote $OutputPath"
} finally {
    Remove-Item -LiteralPath $storePath -Recurse -Force -ErrorAction SilentlyContinue
}
