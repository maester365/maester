<#
    .SYNOPSIS
    Exports the built-in Maester test catalog to JSON for the website test-docs generator.

    .DESCRIPTION
    Imports the Maester module from source (powershell/Maester.psd1), reads every built-in native test
    with Get-MtTest and writes its metadata to a JSON file. website/scripts/generate-test-docs.mjs reads
    that file, plus each test's Test.<ID>.md, to build the test pages of the website.

    Each test also has TenantType, Cloud, Platform, Exclusive and Parameters (name, type, description, default,
    range, allowed values, kind and bound setting), which the test builder reads to load an existing test.

    Each test has its attributes (Product, RelatedProduct, Feature, Area and ResourceType as taxonomy keys),
    the derived Block, Suite and Source, and LegacyTag: the tags it carried in Maester 2.x, which -Tag still
    matches. Taxonomy at the top level gives the display names of the keys and ATT&CK techniques the tests use.

    A test of a suite that implements a published benchmark also has Benchmark, from the framework file of its
    suite (tests/<suite>/frameworks/<key>.json): Framework, Version, Requirement and the requirement's own
    facts, such as the CIS level and profiles. Its Control lists the controls of other frameworks that the
    requirement relates to. A test of another suite that names a Secure Score improvement action, and no other
    framework that has a file, has the Secure Score Benchmark, such as MT.1044. Benchmark is null for every other
    test. Frameworks at the top level gives the Name, Version and Url of each framework by Key.

    TestReplacements maps retired native test IDs to surviving checks so the website
    preserves their historical test-page URLs after consolidation.

    Packs lists the packs that ship with Maester (packs/<name>/maester-pack.json) with the tests of their catalog,
    such as the Zero Trust Assessment's, so the site can show them beside the built-in checks. The Taxonomy names
    the keys and techniques that the packs' tests use as well.

    No tenant connection is needed and no test code is run. Importing the module requires
    Microsoft.Graph.Authentication to be installed (it is a RequiredModule of Maester).

    The output is deterministic: tests are sorted by ID (ordinal, case-insensitive), paths are
    repository-relative with forward slashes, and the file is UTF-8 without BOM with LF line endings.

    .PARAMETER OutputPath
    Where to write the JSON file. Defaults to website/src/data/test-catalog.json, the catalog the website builds from.

    .EXAMPLE
    ./build/docs/Export-MtTestCatalogForDocs.ps1

    Writes website/src/data/test-catalog.json. The website's build turns it into the test pages; `npm run
    export-catalog` (in website/) runs this script.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string] $OutputPath
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..')).Path
if (-not $OutputPath) { $OutputPath = Join-Path -Path $repoRoot -ChildPath 'website' -AdditionalChildPath 'src', 'data', 'test-catalog.json' }

Import-Module (Join-Path -Path $repoRoot -ChildPath 'powershell' -AdditionalChildPath 'Maester.psd1') -Force -WarningAction SilentlyContinue

function ConvertTo-RepoPath {
    param([string] $Path)
    if (-not $Path) { return '' }
    $full = [System.IO.Path]::GetFullPath($Path)
    return [System.IO.Path]::GetRelativePath($repoRoot, $full).Replace('\', '/')
}

function ConvertTo-StringArray {
    param($Value)
    return , @(@($Value) | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { "$_" })
}

$tests = @(Get-MtTest | Where-Object { $_.BuiltIn })
$invalid = @($tests | Where-Object { -not $_.IsValid })
if ($invalid.Count -gt 0) {
    $list = ($invalid | ForEach-Object { "$($_.Id): $(@($_.Errors | ForEach-Object { $_.Message ?? "$_" }) -join '; ')" }) -join [Environment]::NewLine
    throw "Get-MtTest reported $($invalid.Count) invalid built-in test(s):$([Environment]::NewLine)$list"
}

$comparer = [System.StringComparer]::OrdinalIgnoreCase
$sorted = [System.Linq.Enumerable]::ToArray([System.Linq.Enumerable]::OrderBy([object[]]$tests, [Func[object, string]] { param($t) $t.Id }, $comparer))

$module = Get-Module Maester
$catalog = foreach ($t in $sorted) {
    [ordered]@{
        Id                 = $t.Id
        Title              = $t.Title
        Suite              = $t.Suite
        Source             = $t.Source
        Block              = $t.Block
        Product            = if ($t.Product) { "$($t.Product)" } else { '' }
        RelatedProduct     = ConvertTo-StringArray $t.RelatedProduct
        Feature            = if ($t.Feature) { "$($t.Feature)" } else { '' }
        Area               = if ($t.Area) { "$($t.Area)" } else { '' }
        ResourceType       = if ($t.ResourceType) { "$($t.ResourceType)" } else { '' }
        Severity           = $t.Severity
        UserImpact         = if ($t.UserImpact) { "$($t.UserImpact)" } else { '' }
        ImplementationCost = if ($t.ImplementationCost) { "$($t.ImplementationCost)" } else { '' }
        Mitre              = ConvertTo-StringArray $t.Mitre
        Control            = ConvertTo-StringArray $t.Control
        Benchmark          = $t.Benchmark
        Service            = ConvertTo-StringArray $t.Service
        License            = ConvertTo-StringArray $t.License
        Permission         = ConvertTo-StringArray $t.Permission
        TenantType         = ConvertTo-StringArray $t.TenantType
        Cloud              = ConvertTo-StringArray $t.Cloud
        Platform           = ConvertTo-StringArray $t.Platform
        Lifecycle          = "$($t.Lifecycle)"
        ReplacedBy         = if ($t.ReplacedBy) { "$($t.ReplacedBy)" } else { '' }
        LongRunning        = [bool]$t.LongRunning
        Exclusive          = [bool]$t.Exclusive
        Parameters         = @($t.Parameters | Where-Object { $_ -and -not $_.EngineOwned } | ForEach-Object {
                [ordered]@{
                    Name          = $_.Name
                    Type          = $_.Type
                    Description   = "$($_.Description)"
                    Default       = if ($_.HasDefault) { $_.Default } else { $null }
                    Range         = if ($_.Range) { , @($_.Range) } else { $null }
                    AllowedValues = ConvertTo-StringArray $_.AllowedValues
                    Kind          = "$($_.Kind)"
                    Setting       = "$($_.Setting)"
                }
            })
        InstanceSource     = if ($t.InstanceSource) { "$($t.InstanceSource)" } else { '' }
        Tag                = ConvertTo-StringArray $t.Tag
        LegacyTag          = ConvertTo-StringArray (& $module { param($test) (Get-MtSelectionTag -Test $test).Legacy } $t)
        Author             = ConvertTo-StringArray $t.Author
        Contributor        = ConvertTo-StringArray $t.Contributor
        HelpUrl            = if ($t.HelpUrl) { "$($t.HelpUrl)" } else { '' }
        FunctionName       = $t.FunctionName
        File               = ConvertTo-RepoPath $t.File
        MarkdownPath       = ConvertTo-RepoPath $t.MarkdownPath
    }
}
# The packs that ship with Maester, with the tests their catalog lists (packs/<name>/maester-pack.json, Catalog).
$packs = @(foreach ($manifestFile in Get-ChildItem -Path (Join-Path $repoRoot 'packs') -Filter 'maester-pack.json' -Recurse -File | Sort-Object FullName) {
        $manifest = Get-Content -LiteralPath $manifestFile.FullName -Raw | ConvertFrom-Json
        $catalogFile = if ($manifest.Catalog) { Join-Path $manifestFile.DirectoryName $manifest.Catalog }
        if (-not $catalogFile -or -not (Test-Path -LiteralPath $catalogFile)) { continue }
        $packCatalog = Get-Content -LiteralPath $catalogFile -Raw | ConvertFrom-Json
        [ordered]@{
            Id            = $manifest.Id
            Code          = $manifest.Code
            Name          = $manifest.Name
            Description   = $manifest.Description
            Publisher     = $manifest.Publisher
            Homepage      = $manifest.Homepage
            Folder        = ConvertTo-RepoPath $manifestFile.DirectoryName
            Module        = $packCatalog.Module
            ModuleVersion = $packCatalog.ModuleVersion
            Source        = $packCatalog.Source
            # The module's licence, which goes with the text of its tests that the site shows.
            License       = $packCatalog.License
            Tests         = @($packCatalog.Tests)
        }
    })

$taxonomy = & $module { param($tests) Get-MtResultTaxonomy -InputObject $tests } (@($sorted) + @($packs | ForEach-Object { $_.Tests }))

# The frameworks the built-in suites declare, for the names of the keys in Benchmark. Sorted by key (ordinal).
$declared = @(& $module {
        $root = Get-MtMaesterTestFolderPath
        $cache = @{}
        foreach ($manifest in (Get-ChildItem -LiteralPath $root -Filter 'suite.json' -Recurse -File)) {
            Get-MtLoadedFramework -Suite (Get-MtSuiteManifest -File $manifest.FullName -Root $root -Cache $cache)
        }
    } | Where-Object { $_.IsValid })
$frameworks = @([System.Linq.Enumerable]::OrderBy([object[]]$declared, [Func[object, string]] { param($f) $f.Key }, [System.StringComparer]::Ordinal) | ForEach-Object {
        [ordered]@{ Key = $_.Key; Name = $_.Name; Version = $_.Version; Url = $_.Url }
    })

$replacements = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'build/golden/native-test-replacements.psd1')
$orderedReplacements = [ordered]@{}
foreach ($id in ($replacements.Keys | Sort-Object)) { $orderedReplacements[$id] = $replacements[$id] }
$json = ConvertTo-Json -InputObject ([ordered]@{ Taxonomy = $taxonomy; Frameworks = $frameworks; Packs = @($packs); Tests = @($catalog); TestReplacements = $orderedReplacements }) -Depth 6
$json = $json.Replace("`r`n", "`n") + "`n"
$outDir = Split-Path $OutputPath -Parent
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
[System.IO.File]::WriteAllText([System.IO.Path]::GetFullPath($OutputPath), $json, [System.Text.UTF8Encoding]::new($false))
Write-Information -InformationAction Continue "Exported $(@($catalog).Count) built-in tests to $(ConvertTo-RepoPath $OutputPath)."
