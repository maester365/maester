function Invoke-MtRestoreEval {
    <#
    .SYNOPSIS
    Tests restore recipes live in a test tenant (evals L1 to L5), and turns the run into mock data for a pull request.

    .DESCRIPTION
    Invoke-MtRestoreEval proves that a restore recipe works against real Microsoft Graph. For each type it creates its
    own test object, named MaesterRestoreEval-<type>-<run>, backs it up into a store of its own, then changes,
    deletes and restores it with New-MtRestorePlan and Invoke-MtRestore, the same code a real restore runs:

    - L1 round trip, update: a property changed after the backup is put back.
    - L2 round trip, undelete and recreate: the deleted object comes back from the recycle bin with its id, and after
      it is deleted for good it is recreated with a new id.
    - L3 idempotent: a plan made after each restore writes nothing.
    - L4 children: a user removed from the object (a group's members) is added back.
    - L5 clean up: the test objects are deleted and emptied from the recycle bin, and every other object of the type
      has the same content as before.

    It only ever writes to objects it created: it refuses to delete an object whose name does not start with
    MaesterRestoreEval-, the test object's body comes from the recipe's eval section, and a plan that would send a value
    the recipe forbids (a Conditional Access policy's state of enabled) is refused. Conditional Access test policies are
    created disabled, apply to no user and no app, and are only ever switched to report-only. Run it in a test tenant:
    -TestTenant and the tenant's id are required, and the connection needs the recipes' write permissions
    (Connect-Maester -Restore).

    With -GenerateMockData, each restore the run made is written as an offline restore scenario (backup.json, live.json,
    expected-plan.json, expected-requests.json), with every id replaced with a fake fa4efa4e one, the tenant's domains
    with contoso.example and the test objects' names with Contoso ones, then replayed against the emulated tenant to
    check it agrees with what Graph did. Copy the scenarios into powershell/tests/fixtures/restore and paste
    eval-report.md into the pull request.

    Writes, under -OutputPath, a folder for the run with eval-report.md (Maester version, the tenant's licences by SKU,
    each eval's result; never the tenant's name or id), eval-result.json, the eval's backup store and the scenarios.

    For each type whose live evals all passed, eval-report.md ends with a credits.testedBy entry to add to the recipe,
    so maester.dev credits you as its tester (https://maester.dev/contributors). Pass -GitHubLogin to fill in your login.

    .EXAMPLE
    Connect-Maester -Restore
    Invoke-MtRestoreEval -Type entra/group -TenantId 00000000-0000-0000-0000-000000000000 -TestTenant

    Runs the live evals for groups in the test tenant and shows the result.

    .EXAMPLE
    Invoke-MtRestoreEval -TenantId 00000000-0000-0000-0000-000000000000 -TestTenant -GenerateMockData

    Runs the live evals for every recipe that has them, and writes mock data from the run.

    .EXAMPLE
    Invoke-MtRestoreEval -Type entra/group -TenantId 00000000-0000-0000-0000-000000000000 -TestTenant -GitHubLogin octocat

    Runs the live evals for groups, and ends the report with the credits.testedBy entry that credits octocat as a tester.

    .LINK
    https://maester.dev/docs/commands/Invoke-MtRestoreEval
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        # The recipe types to test, such as entra/group. Defaults to every recipe with an eval section.
        [Parameter()]
        [string[]] $Type,

        # The id of the test tenant. The run stops unless it is the tenant you are connected to.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # Says the tenant is a test tenant, where the eval may create, change and delete its own test objects.
        [Parameter(Mandatory)]
        [switch] $TestTenant,

        # The folder the run's results go in. Defaults to ./maester-restore-eval.
        [Parameter()]
        [string] $OutputPath = './maester-restore-eval',

        # Writes each restore of the run as an offline restore scenario with fake ids, names and domains.
        [Parameter()]
        [switch] $GenerateMockData,

        # How long a restore reads an object back until it matches. Defaults to 60 seconds.
        [Parameter()]
        [ValidateRange(5, 600)]
        [int] $VerifySeconds = 60,

        # Your GitHub login, written into the credits.testedBy entry the report suggests for each type that passed.
        [Parameter()]
        [ValidatePattern('^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$', ErrorMessage = '{0} is not a GitHub login.')]
        [string] $GitHubLogin
    )

    Assert-MtBackupEngine
    if (-not $TestTenant) { throw 'Invoke-MtRestoreEval creates, changes and deletes test objects: run it only in a test tenant, with -TestTenant.' }
    $context = Get-MgContext
    if (-not $context) { throw 'Connect first: Connect-Maester -Restore (the eval needs the recipes'' write permissions).' }
    if ([string]$context.TenantId -ne $TenantId) {
        throw "You are connected to tenant $($context.TenantId), not $TenantId. Connect to the test tenant, or pass its id."
    }

    # Under Enable-MtGraphFixture the run goes to an emulated tenant: useful to test the eval, but it proves nothing about Graph.
    # Record mode still sends every request to Graph, so only Replay and Emulate are not live.
    $emulated = [bool]$__MtSession.GraphFixture -and $__MtSession.GraphFixture.Mode -in 'Replay', 'Emulate'
    if ($emulated) { Write-Warning 'Graph replay or emulation is on (Enable-MtGraphFixture): the eval runs against it, not Microsoft Graph, and its report says so.' }
    $recipes = Get-MtRestoreRecipe
    $types = if ($Type) { $Type } else { @($recipes.Values | Where-Object { $_.Eval } | ForEach-Object Type | Sort-Object) }
    # The time (for the next run's age check) and a random part, so two runs started in the same second differ.
    $runId = [datetime]::UtcNow.ToString('yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture) + '-' + [guid]::NewGuid().ToString('n').Substring(0, 6)
    # .NET file writes use the process folder, not PowerShell's location: work with a full path.
    $runFolder = Join-Path -Path $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath) -ChildPath $runId
    $storePath = Join-Path -Path $runFolder -ChildPath 'store'
    $authType = if (Test-MtGraphAppOnlyContext -Context $context) { 'AppOnly' } else { 'Delegated' }

    $results = [System.Collections.Generic.List[object]]::new()
    $transcript = [System.Collections.Generic.List[object]]::new()
    $script:MtRestoreEvalTranscript = $transcript
    try {
        foreach ($t in $types) {
            $recipe = $recipes[$t]
            $reason = if (-not $recipe) { "no restore recipe for $t" } elseif (-not $recipe.Eval) { "the recipe has no eval section$(if ($recipe.Singleton) { ' (a singleton: the eval only writes to objects it creates)' })" } else { $null }
            if ($reason) {
                $results.Add([pscustomobject]@{ PSTypeName = 'Maester.RestoreEvalResult'; Type = $t; Status = 'Skipped'; Error = $reason; Evals = @(); Seconds = 0; Captures = @() })
                continue
            }
            if (-not $PSCmdlet.ShouldProcess("tenant $TenantId", "Create, change, delete and restore a $([Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix) test object of type $t")) { continue }
            Write-Information "Restore eval: $t" -InformationAction Continue
            Write-Verbose "Running the live restore evals for $t."
            $results.Add((Invoke-MtRestoreEvalType -Type $t -RunId $runId -StorePath $storePath -TenantId $TenantId -VerifySeconds $VerifySeconds -Confirm:$false))
        }
    } finally {
        $script:MtRestoreEvalTranscript = $null
    }
    if ($results.Count -eq 0) { return }

    # What can go in a public report: the licences by SKU, never the tenant's name or id.
    $domains = @()
    $skus = @()
    try {
        $org = Invoke-MtGraphTransport -Method GET -Uri 'v1.0/organization?$select=verifiedDomains' -OutputType PSObject
        $domains = @($org.value | ForEach-Object { $_.verifiedDomains } | ForEach-Object { [string]$_.name } | Where-Object { $_ })
    } catch {
        Write-Warning "Could not read the tenant's domains: $($_.Exception.Message)"
    }
    try {
        $skus = @((Invoke-MtGraphTransport -Method GET -Uri 'v1.0/subscribedSkus?$select=skuPartNumber' -OutputType PSObject).value | ForEach-Object { [string]$_.skuPartNumber } | Sort-Object -Unique)
    } catch {
        Write-Warning "Could not read the tenant's licences for the report: $($_.Exception.Message)"
    }
    $sanitizer = [Maester.Engine.Backup.Restore.MtRestoreEvalSanitizer]::new($TenantId, [string[]]$domains)
    $allRecipes = Get-MtRestoreRecipe
    foreach ($r in $results) {
        $nameLength = if ($allRecipes.ContainsKey($r.Type) -and $allRecipes[$r.Type].Eval) { $allRecipes[$r.Type].Eval.NameLength } else { 0 }
        $testName = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor($r.Type, $runId, $nameLength)
        $sanitizer.MapText($testName, "Contoso restore eval $(($r.Type -split '/')[-1])")
        $sanitizer.MapText(($testName -replace '[^A-Za-z0-9]'), "contosorestoreeval$((($r.Type -split '/')[-1]) -replace '[^A-Za-z0-9]')")
        $parentType = if ($allRecipes.ContainsKey($r.Type) -and $allRecipes[$r.Type].Eval) { [string]$allRecipes[$r.Type].Eval.Parent } else { '' }
        if ($parentType -and $allRecipes.ContainsKey($parentType) -and $allRecipes[$parentType].Eval) {
            $parentName = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor($parentType, $runId, $allRecipes[$parentType].Eval.NameLength)
            $sanitizer.MapText($parentName, "Contoso restore eval $(($parentType -split '/')[-1])")
        }
    }

    $scenarios = [System.Collections.Generic.List[object]]::new()
    if ($GenerateMockData -and @($domains).Count -eq 0) {
        Write-Warning 'No mock data written: the tenant''s domains could not be read, so they could not be made fake.'
    } elseif ($GenerateMockData) {
        $scenarioRoot = Join-Path -Path $runFolder -ChildPath 'scenarios'
        foreach ($r in $results) {
            foreach ($capture in $r.Captures) {
                $written = Write-MtRestoreEvalScenario -Root $scenarioRoot -Type $r.Type -Capture $capture -Sanitizer $sanitizer -AuthType $authType -Emulated:$emulated -Confirm:$false
                $offline = if ($written.Folder) { @(Test-MtRestoreEvalScenario -Folder $written.Folder) } else { @() }
                $scenarios.Add([pscustomobject]@{ Type = $r.Type; Name = $written.Name; Folder = $written.Folder; Leftovers = $written.Leftovers; Offline = $offline })
            }
            # R7 and R5 cannot be run in a tenant: derived from the scenarios above.
            $typeFolder = Join-Path -Path $scenarioRoot -ChildPath $r.Type
            if (Test-Path -LiteralPath $typeFolder) {
                foreach ($derived in @(Write-MtRestoreDerivedScenario -Folder $typeFolder -Recipe $recipes[$r.Type] -Confirm:$false)) {
                    $scenarios.Add([pscustomobject]@{ Type = $r.Type; Name = (Split-Path -Path $derived -Leaf); Folder = $derived; Leftovers = @(); Offline = @(Test-MtRestoreEvalScenario -Folder $derived) })
                }
            }
        }
    }

    $version = [string]$ExecutionContext.SessionState.Module.Version
    $report = [System.Text.StringBuilder]::new()
    $null = $report.AppendLine('## Maester restore eval report').AppendLine()
    $null = $report.AppendLine("- Maester $version, PowerShell $($PSVersionTable.PSVersion), $authType sign-in")
    $null = $report.AppendLine("- Run $runId")
    if ($emulated) { $null = $report.AppendLine('- **Against an emulated tenant (Enable-MtGraphFixture), not Microsoft Graph: this run is not evidence of what Graph accepts.**') }
    $null = $report.AppendLine("- Licences: $(if ($skus) { $skus -join ', ' } else { 'not read' })").AppendLine()
    $null = $report.AppendLine('| Type | Eval | Result | Detail |').AppendLine('| --- | --- | --- | --- |')
    $cell = { param([string] $text) ($sanitizer.Sanitize($text) -replace '\|', '\|' -replace '\r?\n', ' ') }
    foreach ($r in $results) {
        if ($r.Error) { $null = $report.AppendLine("| $($r.Type) | | $(if ($r.Status -eq 'Skipped') { 'Skipped' } else { 'Stopped' }) | $(& $cell $r.Error) |") }
        foreach ($e in $r.Evals) {
            $detail = @($e.Detail) + @($e.Differences | ForEach-Object { "differs at $_" }) | Where-Object { $_ }
            $null = $report.AppendLine("| $($r.Type) | $($e.Id) $($e.Title) | $($e.Result) | $(& $cell ($detail -join '; ')) |")
        }
    }
    if ($scenarios.Count) {
        $null = $report.AppendLine().AppendLine('### Mock data').AppendLine()
        foreach ($sc in $scenarios) {
            $state = if ($sc.Leftovers.Count) { "not written: $($sc.Leftovers.Count) value(s) still look real" } elseif ($sc.Offline.Count) { 'written; offline replay differs: ' + (& $cell ($sc.Offline -join '; ')) } else { 'written; replays offline' }
            $null = $report.AppendLine("- $($sc.Type)/$($sc.Name): $state")
        }
    }

    # A live run in which every eval of a type passed earns its tester a credit on the recipe (and on maester.dev).
    $testedBy = [ordered]@{}
    if (-not $emulated) {
        $login = if ($GitHubLogin) { $GitHubLogin } else { '<your-github-login>' }
        $day = [datetime]::UtcNow.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
        foreach ($r in @($results | Where-Object { $_.Status -eq 'Passed' -and @($_.Evals).Count })) {
            $testedBy[$r.Type] = [ordered]@{ github = $login; date = $day; maester = $version; auth = $authType; evals = @($r.Evals | ForEach-Object Id | Sort-Object -Unique) }
        }
    }
    if ($testedBy.Count) {
        $null = $report.AppendLine().AppendLine('### Credit').AppendLine()
        $null = $report.AppendLine('Add this entry to `credits.testedBy` in each recipe, so maester.dev credits you as its tester:').AppendLine()
        foreach ($t in $testedBy.Keys) {
            $null = $report.AppendLine("- $t").AppendLine().AppendLine('  ```json').AppendLine("  $(ConvertTo-Json -InputObject $testedBy[$t] -Compress -Depth 5)").AppendLine('  ```').AppendLine()
        }
    }

    if ($PSCmdlet.ShouldProcess($runFolder, 'Write the restore eval report')) {
        $null = New-Item -Path $runFolder -ItemType Directory -Force
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText((Join-Path -Path $runFolder -ChildPath 'eval-report.md'), $report.ToString(), $utf8)
        $json = [ordered]@{
            formatVersion = '1.0.0'; runId = $runId; emulated = $emulated; maesterVersion = $version; authType = $authType; licences = @($skus)
            types = @($results | ForEach-Object { [ordered]@{ type = $_.Type; status = $_.Status; error = $sanitizer.Sanitize([string]$_.Error); seconds = $_.Seconds
                        evals = @($_.Evals | ForEach-Object { [ordered]@{ id = $_.Id; title = $_.Title; result = $_.Result; detail = $sanitizer.Sanitize([string]$_.Detail); differences = @($_.Differences | ForEach-Object { $sanitizer.Sanitize([string]$_) }) } }) } })
            transcript = @($transcript | ForEach-Object { [ordered]@{ method = $_.Method; path = $sanitizer.Sanitize([string]$_.Path); status = $_.Status; body = $sanitizer.Sanitize([string]$_.Body); response = $sanitizer.Sanitize([string]$_.Response) } })
            testedBy = $testedBy
            scenarios = @($scenarios | ForEach-Object { [ordered]@{ type = $_.Type; name = $_.Name; written = [bool]$_.Folder; leftovers = $_.Leftovers.Count; offline = @($_.Offline | ForEach-Object { $sanitizer.Sanitize([string]$_) }) } })
        }
        # The transcript is meant to be shared: keep it out when the domains could not be made fake, or when anything
        # in the file still looks real.
        $text = ConvertTo-Json -InputObject $json -Depth 20
        $omitted = if (@($domains).Count -eq 0) { 'the tenant''s domains could not be read, so they could not be made fake' }
        elseif (@($sanitizer.Leftovers($text)).Count) { "$(@($sanitizer.Leftovers($text)).Count) value(s) still look real" }
        if ($omitted) {
            Write-Warning "eval-result.json has no transcript: $omitted."
            $json.transcript = @()
            $json.transcriptOmitted = $omitted
            $text = ConvertTo-Json -InputObject $json -Depth 20
            $left = @($sanitizer.Leftovers($text)).Count
            if ($left) { Write-Warning "eval-result.json still holds $left value(s) that look real (in an error or a difference); read it before you share it." }
        }
        [System.IO.File]::WriteAllText((Join-Path -Path $runFolder -ChildPath 'eval-result.json'), $text, $utf8)
        Write-Information "Restore eval report: $(Join-Path -Path $runFolder -ChildPath 'eval-report.md')" -InformationAction Continue
    }

    foreach ($r in $results) {
        [pscustomobject]@{
            PSTypeName = 'Maester.RestoreEvalResult'
            Type       = $r.Type
            Status     = $r.Status
            Error      = $r.Error
            Evals      = $r.Evals
            Seconds    = $r.Seconds
            Scenarios  = @($scenarios | Where-Object Type -EQ $r.Type | ForEach-Object Folder | Where-Object { $_ })
            Report     = Join-Path -Path $runFolder -ChildPath 'eval-report.md'
        }
    }
}
