function Compare-MtTestResult {
    <#
    .SYNOPSIS
    Compares Maester test result JSON files
    .DESCRIPTION
    Will compare the most recent two test result JSON outputs from prior Invoke-Maester
    runs, or will accept any two test result JSON files and provide the tests that have changed.
    Matches tests by Id, then by the ID prefix in older names, or by full name for unprefixed tests.
    A change to the result, effective parameter values or pack version returns one row per test.
    ChangedParameters lists names only. PriorPackVersion and NewPackVersion show the pack versions
    for the test. A Maester version change writes a warning without adding a result row.
    Duplicate IDs are skipped with a warning.
    .EXAMPLE
    Compare-MtTestResult -BaseDir .\test-results
    .EXAMPLE
    $tests = @{
    NewTest   = (Get-Content .\test-results\TestResults-2024-05-21-182925.json | ConvertFrom-Json)
    PriorTest = (Get-Content .\test-results\TestResults-2024-05-20-182925.json | ConvertFrom-Json)
    }
    Compare-MtTestResult @tests

    .LINK
    https://maester.dev/docs/commands/Compare-MtTestResult
    #>
    [CmdletBinding()]
    param (
        [Parameter(ParameterSetName = "Directory", Position = 0, Mandatory = $true)]
        # Path to folder where test results are located. The two newest results will be compared.
        $BaseDir,
        [Parameter(ParameterSetName = "Files", Position = 0, Mandatory = $true)]
        # Path to the previous test result JSON-file to be used as a reference.
        $PriorTest,
        [Parameter(ParameterSetName = "Files", Position = 1, Mandatory = $true)]
        # Path to the newer test result JSON-file to be used as the current result.
        $NewTest
    )

    if ($PSCmdlet.ParameterSetName -eq "Directory") {
        $reportProperties = @("Account", "Blocks", "CurrentVersion", "ExecutedAt", "ErrorCount", "FailedCount", "InvestigateCount", "LatestVersion", "NotRunCount", "PassedCount", "Result", "SkippedCount", "TenantId", "TenantName", "Tests", "TotalCount")
        $reports = @()
        $files = Get-ChildItem "$BaseDir\TestResults-*.json"
        Write-Verbose "Found $($files.Count) TestResults-*.json files in $BaseDir"
        foreach ($file in $files) {
            try {
                $report = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            } catch {
                Write-Warning "Skipping $($file.Name). Could not read it as JSON."
                continue
            }
            $missingProperties = @($reportProperties | Where-Object { $_ -notin $report.PSObject.Properties.Name })
            if ($report.Tests -is [array] -and $report.Tests.Length -eq 0) {
                $missingProperties = @($missingProperties -ne 'TotalCount')
            }
            if ($missingProperties.Count -eq 0) {
                Write-Verbose "Report has all required properties, adding to collection"
                $reports += $report
            } else {
                Write-Warning "Skipping $($file.Name): missing properties $($missingProperties -join ', ')."
            }
        }
        $reports = $reports | Sort-Object ExecutedAt -Descending
        $tenants = $reports | Group-Object TenantId
        $reportsToCompare = @()
        foreach ($tenant in $tenants) {
            if ($tenant.Count -ge 2) {
                $obj = [PSCustomObject]@{
                    tenant  = $tenant.Name
                    reports = $tenant.Group | Select-Object -First 2
                }
                $reportsToCompare += $obj
            }
        }

        foreach ($reportToCompare in $reportsToCompare) {
            Compare-MtTestResult -NewTest $reportToCompare.reports[0] -PriorTest $reportToCompare.reports[1]
        }
    } else {
        function Get-ResultIndex ($Report) {
            if ($null -eq $Report.Tests) { throw 'A result must contain a Tests collection.' }
            if ($null -ne $Report.TotalCount -and $Report.TotalCount -ne @($Report.Tests).Count) {
                throw 'Tests does not match TotalCount. The result may be incomplete.'
            }
            $index = [ordered]@{}
            foreach ($row in $Report.Tests) {
                if (-not $row -or [string]::IsNullOrWhiteSpace($row.Result)) {
                    throw 'A row in Tests is missing its result.'
                }
                # Match Get-MtPreviousResult, keeping unprefixed custom names separate from IDs.
                $id = [string]$row.Id
                if (-not $id -and $row.Name -match '^([^\s:]+):') { $id = $Matches[1] }
                $key = if ($id) { "Id:$id" } elseif ($row.Name) { "Name:$($row.Name)" } else { throw 'A row in Tests has no Id or Name.' }
                if ($index.Contains($key)) {
                    Write-Warning "Skipping duplicate $key. The results cannot be matched reliably."
                    $index[$key] = $null
                } else {
                    $index[$key] = $row
                }
            }
            $index
        }

        function Get-ResultVersion ($Report) {
            if ($Report.CatalogVersion) { return [string]$Report.CatalogVersion }
            $version = $Report.CurrentVersion
            if ($version -is [string]) { return $version }
            if ($null -ne $version.Major) {
                return (@($version.Major, $version.Minor, $version.Build, $version.Revision) | Where-Object { $null -ne $_ -and $_ -ge 0 }) -join '.'
            }
        }

        function Get-ParameterMap ($Row) {
            $map = @{}
            foreach ($parameter in $Row.Parameters) {
                $name = [string]$parameter.Name
                $hasValue = if ($null -eq $parameter) { $false } elseif ($parameter -is [System.Collections.IDictionary]) { $parameter.Contains('Value') } else { $parameter.PSObject.Properties['Value'] }
                if (-not $name -or $map.ContainsKey($name) -or -not $hasValue) {
                    Write-Warning "Cannot compare malformed or duplicate parameters for $($Row.Name)."
                    return
                }
                $map[$name] = $parameter.Value
            }
            $map
        }

        function Get-ChangedParameter ($Prior, $Current) {
            # Legacy reports have no effective values. Missing evidence is not an empty list.
            if ($null -eq $Prior.Parameters -or $null -eq $Current.Parameters) {
                if ($Prior.Parameters -or $Current.Parameters) {
                    Write-Warning "Cannot compare parameters for $($Current.Name). One result has no parameter data."
                }
                return
            }
            if (-not $Prior.Parameters -and -not $Current.Parameters) { return }
            $old = Get-ParameterMap $Prior
            $now = Get-ParameterMap $Current
            if ($null -eq $old -or $null -eq $now) { return }
            foreach ($name in @($old.psbase.Keys + $now.psbase.Keys | Sort-Object -Unique)) {
                if (-not $old.ContainsKey($name) -or -not $now.ContainsKey($name)) {
                    $name
                } elseif ('[redacted]' -in @($old[$name], $now[$name])) {
                    Write-Warning "Cannot compare redacted parameter $name for $($Current.Name)."
                } else {
                    # JSON values keep their types. Object member order does not matter.
                    $a = [System.Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $old[$name] -Depth 100 -Compress))
                    $b = [System.Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $now[$name] -Depth 100 -Compress))
                    if (-not [System.Text.Json.Nodes.JsonNode]::DeepEquals($a, $b)) { $name }
                }
            }
        }

        $prior = Get-ResultIndex $PriorTest
        $current = Get-ResultIndex $NewTest
        $priorVersion = Get-ResultVersion $PriorTest
        $newVersion = Get-ResultVersion $NewTest
        if ($priorVersion -and $newVersion -and $priorVersion -ne $newVersion) {
            Write-Warning "Maester version changed from $priorVersion to $newVersion."
        }

        foreach ($key in @($current.Keys) + @($prior.Keys | Where-Object { -not $current.Contains($_) })) {
            $before = $prior[$key]
            $after = $current[$key]
            if (($prior.Contains($key) -and -not $before) -or ($current.Contains($key) -and -not $after)) { continue }
            $changes = @(if ($before -and $after) { Get-ChangedParameter $before $after })
            $oldPack = $before.Package.Version
            $newPack = $after.Package.Version
            if ($before.Result -eq $after.Result -and -not $changes.Count -and $oldPack -eq $newPack) { continue }

            [pscustomobject]@{
                Name              = if ($after) { $after.Name } else { $before.Name }
                PriorState        = $before.Result
                NewState          = $after.Result
                Id                = if ($key.StartsWith('Id:')) { $key.Substring(3) }
                ChangedParameters = $changes
                PriorPackVersion  = $oldPack
                NewPackVersion    = $newPack
            }
        }
    }
}
