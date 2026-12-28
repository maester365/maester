function Invoke-MtTest {
    <#
    .SYNOPSIS
    Runs one or more Maester native tests through the engine and returns their result rows.

    .DESCRIPTION
    Runs built-in tests by ID, or the native tests (Test.<ID>.ps1) in a file or folder, with the same
    applicability gates, parameter binding and result rows as Invoke-Maester, but without reports.

    This is how a custom test reuses a built-in check (instead of calling its function directly), and
    how a test author runs the test they are writing.

    .PARAMETER Id
    Test IDs to run: exact IDs or '*' wildcards. A family's instance ID runs that instance. The previous ID of a
    built-in test that was renamed runs the test under its current ID.

    .PARAMETER Path
    A Test.<ID>.ps1 file or a folder of them. Without -Id every native test in it runs. A path inside a
    Maester Pack (a folder with maester-pack.json, or under one) runs as that pack, with its helpers and
    connectors, as while writing the pack. In a source checkout, a path under the built-in tests folder
    reloads the selected test source in Maester's module scope, so the test can use private helpers and a
    later -Id run uses its updated definition.

    .PARAMETER Parameter
    Parameter values for the test. Allowed only when exactly one test is selected.

    .PARAMETER Config
    The run configuration: a path, an object or an array of them, as for Invoke-Maester. Defaults to the
    configuration of the current Invoke-Maester run, else the config files found from -Path or the current folder.

    .EXAMPLE
    Invoke-MtTest -Id MT.1005

    Runs the built-in test MT.1005 and returns its result row.

    .EXAMPLE
    Invoke-MtTest -Path ./custom/Test.CONTOSO.1001.ps1 -Parameter @{ MaximumDays = 30 }

    Runs a custom test with a parameter value, as while writing it.

    .EXAMPLE
    Invoke-MtTest -Path ./my-pack

    Runs every test of a Maester Pack from its folder, as while writing the pack.

    .LINK
    https://maester.dev/docs/commands/Invoke-MtTest
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)]
        [string[]] $Id,

        [Parameter()]
        [string] $Path,

        [Parameter()]
        [hashtable] $Parameter,

        [Parameter()]
        [object] $Config
    )

    if (-not $Id -and -not $Path) {
        Write-Error 'Specify the tests to run with -Id, -Path or both.'
        return
    }

    Write-Verbose "Invoke-MtTest: Id=$($Id -join ', ') Path=$Path"
    $tests = [System.Collections.Generic.List[object]]::new()
    $reloadBuiltInSourceTests = $false
    if ($Path) {
        if (-not (Test-Path -LiteralPath $Path)) { Write-Error "The path '$Path' does not exist."; return }
        $root = if (Test-Path -LiteralPath $Path -PathType Container) { (Resolve-Path -LiteralPath $Path).Path } else { Split-Path (Resolve-Path -LiteralPath $Path).Path -Parent }
        # A path inside a Maester Pack runs as that pack, with its helpers and connectors (Maester Packs design, section 7).
        try { $developmentPack = Get-MtPackDevelopmentSet -Path $Path } catch { Write-Error $_.Exception.Message; return }
        if ($developmentPack) {
            $fullPath = (Resolve-Path -LiteralPath $Path).Path
            # A folder matches the files under it, never a sibling that starts with its name (tests vs tests-extra).
            $isFolder = Test-Path -LiteralPath $fullPath -PathType Container
            $prefix = $fullPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
            $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
            foreach ($t in @(Get-MtPackTestInventory -PackSet @($developmentPack))) {
                if (-not $t.File) { continue }
                $inPath = if ($isFolder) { $t.File.StartsWith($prefix, $comparison) } else { [string]::Equals($t.File, $fullPath, $comparison) }
                if ($inPath) { $tests.Add($t) }
            }
        } else {
            # A built-in test in a source checkout needs Maester's module scope for private helpers. The
            # module's catalog may still hold the definition from import, so reload the selected source below.
            $testRoot = [System.IO.Path]::GetFullPath((Get-MtMaesterTestFolderPath))
            $fullPath = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Path).Path)
            $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
            $separator = [System.IO.Path]::DirectorySeparatorChar
            $testRootPrefix = $testRoot.TrimEnd($separator, [System.IO.Path]::AltDirectorySeparatorChar) + $separator
            $customRoot = Join-Path $testRoot 'custom'
            $customRootPrefix = $customRoot.TrimEnd($separator, [System.IO.Path]::AltDirectorySeparatorChar) + $separator
            $withinTestRoot = [string]::Equals($fullPath, $testRoot, $comparison) -or $fullPath.StartsWith($testRootPrefix, $comparison)
            $withinCustomRoot = [string]::Equals($fullPath, $customRoot, [System.StringComparison]::OrdinalIgnoreCase) -or $fullPath.StartsWith($customRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)
            $isBuiltInPath = $withinTestRoot -and -not $withinCustomRoot
            $reloadBuiltInSourceTests = $isBuiltInPath
            $inventoryRoot = if ($isBuiltInPath) { $testRoot } else { $root }
            foreach ($t in @(Get-MtNativeTestInventory -Path $Path -Root $inventoryRoot -BuiltIn:$isBuiltInPath)) { $tests.Add($t) }
        }
    }
    if ($Id) {
        $pool = if ($Path) { @($tests) } else { @(Get-MtTestCatalog) }
        # The tests of packs run by ID too: MP.<Code>, or the code of a pack that ships with Maester.
        $builtInCodes = @(Get-MtBuiltInPack | Where-Object { $_.Manifest -and $_.Manifest.Code } | ForEach-Object { [string]$_.Manifest.Code })
        if (-not $Path -and ($Id | Where-Object { $i = $_; 'MP.' -like $i -or $i -like 'MP.*' -or ($builtInCodes | Where-Object { $_ -like $i -or $i -like "$_*" }) })) {
            $pool = @($pool) + @(Get-MtPackTestInventory -PackSet @(Initialize-MtPackSet) | Where-Object { -not $_.PackStatus })
        }
        $selected = @($pool | Where-Object {
                $t = $_
                (Test-MtIdMatch -Id $t.Id -Pattern $Id) -or ($t.InstanceSource -and ($Id | Where-Object { $_ -like "$($t.Id).*" }))
            })
        $unknown = @($Id | Where-Object { $i = $_; -not ($selected | Where-Object { (Test-MtIdMatch -Id $_.Id -Pattern @($i)) -or ($_.InstanceSource -and $i -like "$($_.Id).*") }) })
        if (-not $Path -and $unknown.Count -gt 0) {
            # A built-in test that was renamed still runs by its previous ID, so a pack or custom test written
            # against an older Maester keeps working (Maester.LegacyIds.json).
            $stillUnknown = [System.Collections.Generic.List[string]]::new()
            $resolvedIds = [System.Collections.Generic.List[string]]::new()
            foreach ($i in $unknown) {
                $currentId = Resolve-MtLegacyTestId -Id $i
                $current = if ($currentId) { @($pool | Where-Object { $_.Id -eq $currentId }) } else { @() }
                if ($current.Count -eq 0) { $stillUnknown.Add($i); continue }
                Write-Verbose "Invoke-MtTest: $i is now $currentId; running $currentId."
                foreach ($t in $current) { if ($selected -notcontains $t) { $selected += $t } }
                $resolvedIds.Add($currentId)
            }
            $unknown = $stillUnknown.ToArray()
            # The plan selects by these IDs below, so the current IDs join the requested ones.
            if ($resolvedIds.Count -gt 0) { $Id = @($Id) + $resolvedIds.ToArray() }
        }
        if ($unknown.Count -gt 0) {
            Write-Error "No native test matches: $($unknown -join ', '). Use Get-MtTest to list the tests."
            if ($selected.Count -eq 0) { return }
        }
        $tests = [System.Collections.Generic.List[object]]::new()
        foreach ($t in $selected) { $tests.Add($t) }
    }
    if ($tests.Count -eq 0) { Write-Error 'No native tests to run.'; return }
    if ($Parameter -and $tests.Count -ne 1) { Write-Error "-Parameter can be used only when exactly one test is selected; $($tests.Count) are."; return }

    if ($reloadBuiltInSourceTests) {
        $maester = $ExecutionContext.SessionState.Module
        $loadTestFile = [scriptblock]::Create(@'
. $args[0]
foreach ($name in @($args[1])) {
    $function = Get-Item -LiteralPath "Function:\$name" -ErrorAction Stop
    [pscustomobject]@{ Name = $name; ScriptBlock = $function.ScriptBlock }
}
'@)
        $reloadedTests = [System.Collections.Generic.List[object]]::new()
        $catalog = @(Get-MtTestCatalog)
        $reloadTests = @($tests | Where-Object { $_.BuiltIn -and $_.File -and $_.Errors.Count -eq 0 })
        $pathComparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
        $functionOwnersByFile = [System.Collections.Generic.Dictionary[string, object]]::new($pathComparer)
        foreach ($owner in @($reloadTests) + @($catalog)) {
            $file = [string]$owner.File
            if (-not $file) { continue }
            if (Test-Path -LiteralPath $file -PathType Leaf) { $file = (Resolve-Path -LiteralPath $file).Path }
            if (-not $functionOwnersByFile.ContainsKey($file)) {
                $currentNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                $ownedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                $functionOwnersByFile.Add($file, [pscustomobject]@{
                        File         = $file
                        CurrentNames = $currentNames
                        OwnedNames   = $ownedNames
                    })
            }
            $functionOwner = $functionOwnersByFile[$file]
            foreach ($name in @($owner.FunctionName, $owner.InstanceSource) | Where-Object { $_ }) {
                $null = $functionOwner.OwnedNames.Add([string]$name)
            }
            if ($functionOwner.CurrentNames.Count -eq 0 -and (Test-Path -LiteralPath $file -PathType Leaf)) {
                $tokens = $null
                $parseErrors = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors)
                if (-not $parseErrors) {
                    foreach ($name in @($ast.EndBlock.Statements |
                                Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } |
                                ForEach-Object Name)) {
                        $null = $functionOwner.CurrentNames.Add([string]$name)
                        $null = $functionOwner.OwnedNames.Add([string]$name)
                    }
                }
            }
        }
        $functionOwners = @($functionOwnersByFile.Values)

        foreach ($test in $reloadTests) {
            $testFile = (Resolve-Path -LiteralPath $test.File).Path
            $idCollision = @($catalog | Where-Object {
                    $_.Id -eq $test.Id -and -not [string]::Equals($_.File, $testFile, $comparison)
                })
            $functionOwner = @($functionOwners | Where-Object {
                    [string]::Equals($_.File, $testFile, $comparison)
                } | Select-Object -First 1)
            $testFunctionNames = if ($functionOwner -and $functionOwner[0].CurrentNames.Count -gt 0) {
                @($functionOwner[0].CurrentNames)
            }
            else {
                @($test.FunctionName, $test.InstanceSource) | Where-Object { $_ }
            }
            $functionCollisionName = $null
            foreach ($name in $testFunctionNames) {
                $functionCollision = @($functionOwners | Where-Object {
                        $_.OwnedNames -contains $name -and -not [string]::Equals($_.File, $testFile, $comparison)
                    } | Select-Object -First 1)
                if ($functionCollision.Count -gt 0) {
                    $functionCollisionName = $name
                    break
                }
            }
            if ($idCollision.Count -gt 0 -or $functionCollisionName) {
                $test.Errors.Add([pscustomobject]@{
                        Code    = 'DuplicateId'
                        Message = if ($idCollision.Count -gt 0) {
                            "Another test file has the ID $($test.Id)."
                        }
                        else {
                            "Another test file defines the function $functionCollisionName."
                        }
                        Line    = $test.Line
                    })
                continue
            }

            try {
                $loadArguments = [object[]]::new(2)
                $loadArguments[0] = $test.File
                $loadArguments[1] = [string[]]$testFunctionNames
                $definitions = @($maester.SessionState.InvokeCommand.InvokeScript($false, $loadTestFile, $null, $loadArguments))
                foreach ($definition in $definitions) {
                    Set-Item -LiteralPath "Function:\script:$($definition.Name)" -Value $definition.ScriptBlock -ErrorAction Stop
                }
                $reloadedTests.Add($test)
            }
            catch {
                $test.Errors.Add([pscustomobject]@{
                        Code    = 'LoadFailed'
                        Message = "The file could not be loaded: $($_.Exception.Message)"
                        Line    = 1
                    })
            }
        }

        if ($reloadedTests.Count -gt 0) {
            # ID runs use the cached metadata as well as the reloaded module-scope functions.
            foreach ($test in $reloadedTests) {
                $index = 0
                while ($index -lt $catalog.Count -and $catalog[$index].Id -ne $test.Id) { $index++ }
                if ($index -lt $catalog.Count) {
                    $catalog[$index] = $test
                }
                else {
                    $catalog += $test
                }
            }
            $script:__MtTestCatalog = $catalog
        }
    }

    # Called by a test during an Invoke-Maester run, the run's config is kept; otherwise it is resolved for
    # this call (the config a finished run leaves in the session must not apply to a later standalone call).
    $savedConfig = $__MtSession.MaesterConfig
    $insideRun = $null -ne $savedConfig -and -not [string]::IsNullOrEmpty([Maester.Engine.MtSession]::GetCurrentTest())
    $ownsConfig = -not $insideRun -or $null -ne $Config
    # Invoke-Maester sets the admin portal URLs at the start of each run. Outside a run, like the config, they are
    # set for this call from the current connection and restored afterwards; without them, the links that tests
    # build to the portals are relative (#view/...). A cloud with no known portal URLs keeps the links relative.
    $savedPortalUrl = $__MtSession.AdminPortalUrl
    # Graph record and replay from MAESTER_GRAPH_FIXTURE_MODE, before the connection is looked at.
    Initialize-MtGraphFixture
    if (-not $insideRun) {
        try {
            Initialize-MtSession
        } catch {
            $__MtSession.AdminPortalUrl = @{}
            Write-Verbose "The admin portal URLs could not be set, so the portal links stay relative: $($_.Exception.Message)"
        }
    }
    try {
        if ($ownsConfig) {
            $searchPath = if ($Path) { $(if (Test-Path -LiteralPath $Path -PathType Container) { $Path } else { Split-Path $Path -Parent }) } else { (Get-Location).Path }
            $__MtSession.MaesterConfig = Resolve-MtRunConfig -Path $searchPath -Config $Config -WarningAction SilentlyContinue
        }
        $runConfig = $__MtSession.MaesterConfig
        if ($ownsConfig) { Assert-MtGlobalSetting -RunConfig $runConfig }
        $selection = Resolve-MtSelection -RunConfig $runConfig -TestId @($tests | ForEach-Object { $_.Id })
        # The caller named the tests: the allow-list and the selectors of the config do not apply.
        $selection.DefaultAction = 'Run'
        foreach ($selector in 'Product', 'Feature', 'Area', 'Severity', 'Suite') { $selection.$selector = [string[]]@() }
        # Instance IDs given with -Id select those instances only.
        if ($Id) { $selection.TestId = @(@($tests | ForEach-Object { $_.Id }) | Where-Object { $tid = $_; $Id | Where-Object { $tid -like $_ } }) + @($Id | Where-Object { $i = $_; $tests | Where-Object { $_.InstanceSource -and $i -like "$($_.Id).*" } }) }
        $services = @($tests | ForEach-Object { $_.Service } | Where-Object { $_ } | Select-Object -Unique)
        $context = Get-MtTenantContext -Service $(if ($services) { $services } else { @('Graph') }) -Environment $(if ($runConfig.PSObject.Properties['Environment']) { $runConfig.Environment } else { $null })
        $override = @{}
        if ($Parameter) { $override[$tests[0].Id] = $Parameter }
        $plan = @(Resolve-MtNativePlan -Test @($tests) -Selection $selection -RunConfig $runConfig -TenantContext $context -ParameterOverride $override)
        Invoke-MtNativePlan -Plan $plan -RunConfig $runConfig -Selection $selection
    } finally {
        if ($ownsConfig) { $__MtSession.MaesterConfig = $savedConfig }
        if (-not $insideRun) { $__MtSession.AdminPortalUrl = $savedPortalUrl }
    }
}
