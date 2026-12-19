<#
    .SYNOPSIS
    Returns the explicit replacements of built-in test IDs, old ID to new ID.

    .DESCRIPTION
    Reads build/golden/native-test-replacements/<old ID>.txt, one file per replaced ID, each holding the ID of
    the test that took its place, or the word retired for a test removed with no replacement. One file per ID keeps pull requests that retire different tests from
    conflicting with each other. The result is a dictionary sorted by old ID, with case-insensitive keys.

    .EXAMPLE
    $replacements = & ./build/golden/Get-MtNativeTestReplacement.ps1

    Returns every replacement, for example $replacements['CISA.MS.EXO.11.1'] is 'CISA.MS.SECURITYSUITE.2.1'.
#>

[CmdletBinding()]
[OutputType([System.Collections.Generic.SortedDictionary[string, string]])]
param (
    # Root of the Maester repository.
    [string] $RepoRoot = (Resolve-Path "$PSScriptRoot/../..").Path
)

$ErrorActionPreference = 'Stop'
$folder = Join-Path $RepoRoot 'build/golden/native-test-replacements'
$replacements = [System.Collections.Generic.SortedDictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
# A repository without the folder (such as a test fixture) has no replacements.
$files = @(if (Test-Path -LiteralPath $folder -PathType Container) { Get-ChildItem -LiteralPath $folder -File -Filter '*.txt' })
foreach ($oldId in @($files | ForEach-Object { $_.Name.Substring(0, $_.Name.Length - 4) })) {
    $newId = (Get-Content -LiteralPath (Join-Path $folder "$oldId.txt") -Raw).Trim()
    if (-not $newId -or $newId -match '\s') { throw "native-test-replacements/$oldId.txt must hold one test ID, not '$newId'." }
    $replacements[$oldId] = $newId
}
# The comma keeps PowerShell from unrolling the dictionary into its entries.
,$replacements
