<#
.SYNOPSIS
    Writes the list of people for the Featured contributor panel of the console dashboard.

.DESCRIPTION
    Reads the contributor data of the website (website/src/data/contributors.json, which the website's own
    tooling derives from the git history) and writes what the panel shows: the name, the GitHub handle, how
    many tests the person wrote, how many they improved, and the year of their first contribution. The list
    ships with the module, so a run looks nothing up.

    People who are pinned last on the contributors page are left out, as they are from its highlights.

    It also writes the list for Maester Backup's dashboard (-BackupDestination): the people who wrote, tested live
    or fixed a restore recipe, with how many and the products those are for. Everyone who did is listed there,
    maintainers too, so the panel is never empty while there is a recipe.

    Run it without parameters to refresh powershell/assets/ConsoleContributors.json. Build-MaesterModule.ps1
    runs it for the built module, so a release always has the current list. Do not edit the file by hand.

.PARAMETER Source
    The contributor data of the website.

.PARAMETER Destination
    The file to write.

.PARAMETER BackupDestination
    The file to write for Maester Backup's dashboard.

.EXAMPLE
    ./build/Update-ConsoleContributors.ps1
#>
[CmdletBinding()]
param (
    [Parameter()]
    [string] $Source = "$PSScriptRoot/../website/src/data/contributors.json",

    [Parameter()]
    [string] $Destination = "$PSScriptRoot/../powershell/assets/ConsoleContributors.json",

    [Parameter()]
    [string] $BackupDestination = "$PSScriptRoot/../powershell/assets/ConsoleBackupContributors.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$data = Get-Content -LiteralPath $Source -Raw | ConvertFrom-Json
$lines = foreach ($contributor in $data.profiles) {
    $has = { param($name) $contributor.PSObject.Properties[$name] -and $null -ne $contributor.$name }
    if ((& $has 'pinLast') -and $contributor.pinLast) { continue }
    if (-not (& $has 'github') -or -not $contributor.github) { continue }
    $since = if ((& $has 'firstContribution') -and "$($contributor.firstContribution)" -match '^(\d{4})') { [int]$Matches[1] } else { 0 }
    [ordered]@{
        Name         = if ((& $has 'name') -and $contributor.name) { [string]$contributor.name } else { [string]$contributor.github }
        GitHub       = [string]$contributor.github
        Tests        = if (& $has 'testsAuthored') { @($contributor.testsAuthored).Count } else { 0 }
        Improvements = if (& $has 'testsContributed') { @($contributor.testsContributed).Count } else { 0 }
        Since        = $since
    } | ConvertTo-Json -Compress
}

# The people behind Maester Backup's restore recipes, most work first.
$backupPeople = foreach ($contributor in $data.profiles) {
    if (-not $contributor.PSObject.Properties['restoreWork'] -or -not $contributor.github) { continue }
    $work = @($contributor.restoreWork | Where-Object { $_ })
    if ($work.Count -eq 0) { continue }
    $recipes = @($work | Where-Object { $_.role -in 'author', 'contributor' } | ForEach-Object type | Sort-Object -Unique).Count
    $tested = @($work | Where-Object { $_.role -eq 'tester' } | ForEach-Object type | Sort-Object -Unique).Count
    $fixes = @($work | Where-Object { $_.role -eq 'fixer' }).Count
    $products = @(if ($contributor.PSObject.Properties['restoreProducts']) { $contributor.restoreProducts | ForEach-Object name })
    [pscustomobject]@{
        Score = $recipes * 5 + $tested * 3 + $fixes * 3 + @($work | Where-Object { $_.role -eq 'reporter' }).Count
        Line  = [ordered]@{
            Name     = if ($contributor.name) { [string]$contributor.name } else { [string]$contributor.github }
            GitHub   = [string]$contributor.github
            Recipes  = $recipes
            Tested   = $tested
            Fixes    = $fixes
            Products = [string[]]$products
        } | ConvertTo-Json -Compress
    }
}
$backupLines = @($backupPeople | Sort-Object -Property Score -Descending -Stable | ForEach-Object Line)

# One person to a line, so that a change to the list reads well in a diff.
foreach ($file in @(@{ Path = $Destination; Lines = @($lines) }, @{ Path = $BackupDestination; Lines = $backupLines })) {
    $json = if ($file.Lines.Count) { "[`n" + ($file.Lines -join ",`n") + "`n]`n" } else { "[]`n" }
    $folder = Split-Path -Path $file.Path -Parent
    if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder -Force }
    [System.IO.File]::WriteAllText($file.Path, $json, [System.Text.UTF8Encoding]::new($false))
    Write-Information "   Generated: $(Split-Path -Path $file.Path -Leaf) ($($file.Lines.Count) contributors)" -InformationAction Continue
}
