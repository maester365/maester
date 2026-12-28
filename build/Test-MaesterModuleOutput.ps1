<#
.SYNOPSIS
    Validates the built Maester module output produced by Build-MaesterModule.ps1.

.DESCRIPTION
    Runs post-build validation checks against the built module directory:

    - Confirms all expected files and directories are present.
    - Confirms the generated test metadata bundle is valid and populated.
    - Optionally confirms the manifest ModuleVersion matches an expected version.
    - Imports the built module and confirms the exported command count meets a minimum.
    - Exercises runtime companion Markdown resolution from the generated bundle.
    - Confirms comment-based help survived consolidation for a sample of functions.

    Throws a terminating error on the first failed check, making it suitable as a
    fail-fast validation step in CI workflows.

.PARAMETER ModulePath
    Path to the built module directory. Defaults to ../module relative to this script.

.PARAMETER ExpectedVersion
    Optional version the built manifest must declare. A prerelease suffix
    (for example 2.1.5-preview) is stripped before comparison because the manifest
    stores the prerelease label separately from ModuleVersion.

.PARAMETER MinimumCommandCount
    Minimum number of commands the built module must export. Defaults to 60 (Maester 3.0 exports no check functions).

.EXAMPLE
    ./build/Test-MaesterModuleOutput.ps1

    Validates the default ./module build output.

.EXAMPLE
    ./build/Test-MaesterModuleOutput.ps1 -ModulePath ./module -ExpectedVersion '2.1.5-preview'

    Validates the build output and confirms the manifest version matches 2.1.5.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'CI console script that reports progress to the workflow log.')]
[CmdletBinding()]
param (
    [Parameter()]
    [string] $ModulePath = "$PSScriptRoot/../module",

    [Parameter()]
    [string] $ExpectedVersion,

    [Parameter()]
    [ValidateRange(1, [int]::MaxValue)]
    [int] $MinimumCommandCount = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ModulePath = (Resolve-Path -LiteralPath $ModulePath).Path
Write-Host "── Validating built module at $ModulePath" -ForegroundColor Cyan

# ──────────────────────────────────────────────────────────────────────────────
# Check 1 — Expected files and directories are present
# ──────────────────────────────────────────────────────────────────────────────

$ExpectedItems = @(
    'Maester.psd1'
    'Maester.psm1'
    'Maester.TestMetadata.json'
    'OrcaClasses.ps1'
    'Maester.Format.ps1xml'
    'assets'
    'lib/Maester.Engine.dll'
    'lib/auth/Maester.Auth.dll'
    'lib/auth/Microsoft.Identity.Client.dll'
    'builtin-pester'
    'builtin-pester/maester-config.json'
    'assets/templates/custom/README.md'
    'packs'
)

foreach ($Item in $ExpectedItems) {
    $ItemPath = Join-Path $ModulePath $Item
    if (-not (Test-Path -LiteralPath $ItemPath)) {
        throw "Build output is missing expected item: $Item"
    }
}
Write-Host "   Verified: $($ExpectedItems.Count) expected files and directories present"

# ──────────────────────────────────────────────────────────────────────────────
# Check 2 — Test metadata bundle is valid and populated
# ──────────────────────────────────────────────────────────────────────────────

$TestMetadataPath = Join-Path $ModulePath 'Maester.TestMetadata.json'
$TestMetadata = Get-Content -LiteralPath $TestMetadataPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
$TestMetadataCount = @($TestMetadata.PSObject.Properties).Count
if ($TestMetadataCount -eq 0) {
    throw 'Test metadata bundle does not contain any entries.'
}
Write-Host "   Verified: test metadata bundle contains $TestMetadataCount entries"

# ──────────────────────────────────────────────────────────────────────────────
# Check 3 — Manifest version matches the expected (stamped) version
# ──────────────────────────────────────────────────────────────────────────────

$ManifestPath = Join-Path $ModulePath 'Maester.psd1'
$Manifest = Import-PowerShellDataFile -Path $ManifestPath

if ($ExpectedVersion) {
    # The manifest stores the prerelease label separately from ModuleVersion.
    $ExpectedBaseVersion = ($ExpectedVersion -split '-')[0]
    if ($Manifest.ModuleVersion -ne $ExpectedBaseVersion) {
        throw "Manifest ModuleVersion '$($Manifest.ModuleVersion)' does not match expected version '$ExpectedBaseVersion' (from '$ExpectedVersion')."
    }
    Write-Host "   Verified: ModuleVersion $($Manifest.ModuleVersion) matches expected version"
} else {
    Write-Host "   Manifest ModuleVersion: $($Manifest.ModuleVersion) (no expected version supplied)"
}

# ──────────────────────────────────────────────────────────────────────────────
# Check 4 — Module imports and exports the expected number of commands
# ──────────────────────────────────────────────────────────────────────────────

# Import from a child scope that has ended by the time the checks run, the way a script such as
# Build-LocalMaester.ps1 or a CI step imports the module for its caller (see Check 4b).
$ImportedModules = @(& { Import-Module $ManifestPath -Force -Global -PassThru -ErrorAction Stop })
$ImportedModule = $ImportedModules | Where-Object { $_.Name -eq 'Maester' } | Select-Object -First 1
if (-not $ImportedModule) {
    throw 'Import-Module did not return the Maester module object.'
}

$CommandCount = $ImportedModule.ExportedCommands.Count
if ($CommandCount -lt $MinimumCommandCount) {
    throw "Built module exports $CommandCount commands; expected at least $MinimumCommandCount."
}
Write-Host "   Verified: module imports and exports $CommandCount commands"

# The engine loads as a nested module: the attribute type resolves and its cmdlet stays private.
if (-not ('MaesterTestAttribute' -as [type])) {
    throw 'The engine DLL did not load: [MaesterTestAttribute] is not available after importing the module.'
}
if ($ImportedModule.ExportedCommands.ContainsKey('Invoke-MtEngineRun')) {
    throw 'The engine cmdlet Invoke-MtEngineRun must not be exported.'
}
if (-not (& $ImportedModule { Get-Command Invoke-MtEngineRun -ErrorAction SilentlyContinue })) {
    throw 'The engine cmdlet Invoke-MtEngineRun is not available inside the module.'
}
Write-Host '   Verified: engine DLL loaded (attribute types and scheduler)'

# Tab completion is registered by the consolidated Maester.psm1 and reads Maester.TestCatalog.json directly. Checked
# before anything loads the catalog, so the first completion takes that path.
foreach ($check in @(@{ Line = 'Invoke-Maester -Product exo'; Expected = 'exchange' }, @{ Line = 'Invoke-Maester -TestId MT.100'; Expected = 'MT.1005' })) {
    $completions = @((TabExpansion2 -inputScript $check.Line -cursorColumn $check.Line.Length).CompletionMatches | ForEach-Object CompletionText)
    if ($completions -notcontains $check.Expected) { throw "Tab completion of '$($check.Line)' did not offer $($check.Expected): $($completions -join ', ')" }
}
Write-Host '   Verified: tab completion of product keys and test IDs'

# The shipped catalog reads back with the same gates as the source: an empty list must stay empty, or every
# test would look platform-, tenant- or cloud-restricted.
$catalogRows = @(& $ImportedModule { Get-MtTestCatalog })
if ($catalogRows.Count -eq 0) { throw 'The built module has no native tests in Maester.TestCatalog.json.' }
$badGate = @($catalogRows | Where-Object { @($_.Platform) -contains $null -or @($_.TenantType) -contains $null -or @($_.Cloud) -contains $null -or @($_.Service) -contains $null })
if ($badGate.Count -gt 0) { throw "Catalog rows with an empty applicability value: $(($badGate | Select-Object -First 5 | ForEach-Object Id) -join ', ')" }
$invalid = @($catalogRows | Where-Object { $_.Errors.Count -gt 0 })
if ($invalid.Count -gt 0) { throw "Invalid native tests in the catalog: $(($invalid | Select-Object -First 5 | ForEach-Object Id) -join ', ')" }
Write-Host "   Verified: native test catalog loads $($catalogRows.Count) tests with clean applicability gates"

# A framework file ships beside the suite.json that declares it, and the catalog carries what it says about each
# test (test attribute design, section 6).
$frameworkCount = 0
foreach ($suiteFile in Get-ChildItem -LiteralPath (Join-Path $ModulePath 'builtin-pester') -Filter 'suite.json' -Recurse -File) {
    $suite = Get-Content -LiteralPath $suiteFile.FullName -Raw | ConvertFrom-Json
    if (-not $suite.PSObject.Properties['Frameworks']) { continue }
    foreach ($framework in @($suite.Frameworks)) {
        $frameworkFile = Join-Path $suiteFile.DirectoryName "frameworks/$($framework.Key).json"
        if (-not (Test-Path -LiteralPath $frameworkFile)) { throw "Build output is missing the framework file of '$($framework.Key)': $frameworkFile" }
        $withBenchmark = @($catalogRows | Where-Object { $_.PSObject.Properties['Benchmark'] -and $_.Benchmark -and $_.Benchmark.Framework -eq $framework.Key })
        if ($withBenchmark.Count -eq 0) { throw "No test in the catalog carries a Benchmark of the framework '$($framework.Key)'." }
        $frameworkCount++
    }
}
Write-Host "   Verified: $frameworkCount framework files ship beside their suite.json and their tests carry a Benchmark"

# ──────────────────────────────────────────────────────────────────────────────
# Check 4b — ORCA classes resolve inside the module
# ──────────────────────────────────────────────────────────────────────────────

# Check 4 imported the module from a scope that has since ended. Classes defined in the
# importer's scope (ScriptsToProcess) are gone by now, so this fails unless Maester.psm1
# defines them in the module's own scope.
try {
    $null = & $ImportedModule { New-Object -TypeName PolicyInfo; New-Object -TypeName ORCA100 }
} catch {
    throw "ORCA classes do not resolve inside the built module: $($_.Exception.Message)"
}
Write-Host '   Verified: ORCA classes resolve inside the module'

# ──────────────────────────────────────────────────────────────────────────────
# Check 5 — Runtime result details resolve companion Markdown from the bundle
# ──────────────────────────────────────────────────────────────────────────────

$MetadataProbeCommand = 'Test-MtCisaDlpSensitiveInformation'
$MetadataProbeProperty = $TestMetadata.PSObject.Properties[$MetadataProbeCommand]
if (-not $MetadataProbeProperty) {
    throw "Test metadata bundle is missing the runtime probe entry: $MetadataProbeCommand"
}

$MetadataProbeTestName = '__MaesterBuildMetadataProbe'
$MetadataProbeValue = 'Metadata bundle runtime probe'
$MetadataProbeResult = & $ImportedModule {
    param($TestName, $ProbeValue)

    function Test-MtCisaDlpSensitiveInformation {
        param($Name, $Result)

        Add-MtTestResultDetail -TestName $Name -TestTitle $Name -Result $Result
    }

    Test-MtCisaDlpSensitiveInformation -Name $TestName -Result $ProbeValue
    $__MtSession.TestResultDetail[$TestName]
} $MetadataProbeTestName $MetadataProbeValue

$ExpectedProbeDescription = $MetadataProbeProperty.Value.Description
$ExpectedProbeResult = $MetadataProbeProperty.Value.Result.Replace('%TestResult%', $MetadataProbeValue)
if (-not $MetadataProbeResult) {
    throw 'Built module did not record result details during the metadata runtime probe.'
}
if ($MetadataProbeResult.TestDescription -ne $ExpectedProbeDescription) {
    throw 'Built module did not resolve the expected companion Markdown description at runtime.'
}
if ($MetadataProbeResult.TestResult -ne $ExpectedProbeResult) {
    throw 'Built module did not render the expected companion Markdown result at runtime.'
}
Write-Host "   Verified: runtime result details resolve companion Markdown from $MetadataProbeCommand"

# ──────────────────────────────────────────────────────────────────────────────
# Check 6 — Comment-based help survived consolidation for a sample of functions
# ──────────────────────────────────────────────────────────────────────────────

$SampleFunctions = @('Invoke-Maester', 'Connect-Maester', 'Get-MtRole', 'Add-MtTestResultDetail')

foreach ($FunctionName in $SampleFunctions) {
    $Help = Get-Help -Name $FunctionName -ErrorAction Stop

    # When comment-based help is missing or broken, Get-Help falls back to an
    # auto-generated synopsis that begins with the function name and its syntax.
    if ([string]::IsNullOrWhiteSpace($Help.Synopsis) -or $Help.Synopsis.TrimStart().StartsWith($FunctionName)) {
        throw "Comment-based help is missing or broken for $FunctionName (synopsis: '$($Help.Synopsis)')."
    }
}
Write-Host "   Verified: comment-based help intact for $($SampleFunctions.Count) sample functions"

$ImportedModules | Remove-Module -Force -ErrorAction SilentlyContinue

Write-Host '── Built module validation passed' -ForegroundColor Green
