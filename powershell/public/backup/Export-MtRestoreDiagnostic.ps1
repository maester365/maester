function Export-MtRestoreDiagnostic {
    <#
    .SYNOPSIS
    Collects what is needed to fix a restore that failed into one zip file, ready to give to an AI assistant or attach
    to a GitHub issue.

    .DESCRIPTION
    Export-MtRestoreDiagnostic writes a zip with the plan, its journal (every request that failed, with Graph's status
    and error), the restore recipes and catalogue entries of the types in the plan, the backed-up objects the plan
    restores, the Maester, PowerShell and engine versions, and PROMPT.md: instructions for an AI assistant that say
    what the files are and what to look at.

    Before anything is written, the tenant id is replaced with a placeholder and email addresses and user principal
    names are replaced with user@example.invalid. Object ids and the objects' settings stay, as they are what is needed
    to find the cause. Read the files before you share them; leave the backed-up objects out with -ExcludeObjects.

    Every restore that fails ends with the command to run, for example
    Export-MtRestoreDiagnostic -PlanId 20261227T043000Z-1a2b3c4d.

    .EXAMPLE
    Export-MtRestoreDiagnostic -PlanId 20261227T043000Z-1a2b3c4d

    Writes ./maester-restore-20261227T043000Z-1a2b3c4d.zip.

    .EXAMPLE
    Export-MtRestoreDiagnostic -PlanId 20261227T043000Z-1a2b3c4d -ExcludeObjects -OutputPath ./restore-issue.zip

    Writes the diagnostic without the backed-up objects.

    .LINK
    https://maester.dev/docs/commands/Export-MtRestoreDiagnostic
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter()]
        [string] $Path = './maester-backup',

        # The restore plan.
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $PlanId,

        # The zip file to write. Defaults to ./maester-restore-<planId>.zip.
        [Parameter()]
        [string] $OutputPath,

        # Leave the backed-up objects out of the zip.
        [Parameter()]
        [switch] $ExcludeObjects
    )

    process {
        $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "There is no backup store in '$root'." }
        $store = Get-MtBackupStore -Path $root
        $plan = [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $PlanId)
        $zipPath = if ($OutputPath) { $OutputPath } else { "./maester-restore-$($plan.PlanId).zip" }
        $zipPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($zipPath)

        $tenantId = $plan.TenantId
        $sanitize = {
            param([string] $Text)
            if ($null -eq $Text) { return $null }
            $Text = $Text -replace [regex]::Escape($tenantId), 'fa4efa4e-0000-4000-8000-000000000000'
            $Text -replace '[A-Za-z0-9._%+\-#]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}', 'user@example.invalid'
        }

        Write-Verbose "Collecting the diagnostic of restore plan $($plan.PlanId) into '$zipPath'."
        $folder = Join-Path ([System.IO.Path]::GetTempPath()) "maester-restore-$([guid]::NewGuid().ToString('n'))"
        $null = New-Item -ItemType Directory -Path $folder
        try {
            $write = {
                param([string] $Name, [string] $Content)
                $file = Join-Path $folder $Name
                $null = New-Item -ItemType Directory -Path (Split-Path $file) -Force
                [System.IO.File]::WriteAllText($file, (& $sanitize $Content), [System.Text.UTF8Encoding]::new($false))
            }

            & $write 'plan.json' $plan.ToJson()
            $journal = Join-Path $root "restores/$($plan.PlanId)/journal.ndjson"
            $journalText = if (Test-Path -LiteralPath $journal) { [System.IO.File]::ReadAllText($journal) } else { '' }
            & $write 'journal.ndjson' $journalText

            $recipes = Get-MtRestoreRecipe
            $types = @($plan.Steps | ForEach-Object Type | Sort-Object -Unique)
            foreach ($type in $types) {
                $fileName = $type -replace '[^A-Za-z0-9.\-]', '_'
                $recipeFile = Join-Path $ExecutionContext.SessionState.Module.ModuleBase "assets/backup/restore/$type/recipe.json"
                if (Test-Path -LiteralPath $recipeFile) { & $write "recipes/$fileName.json" ([System.IO.File]::ReadAllText($recipeFile)) }
                $entry = Get-MtBackupCatalogue -Type $type
                if ($entry) { & $write "catalogue/$fileName.json" ($entry | ConvertTo-Json -Depth 20) }
            }

            if (-not $ExcludeObjects) {
                $manifest = Read-MtBackupManifest -Store $store -SnapshotId $plan.SnapshotId
                foreach ($step in $plan.Steps) {
                    $record = @($manifest.types | Where-Object type -EQ $step.Type | ForEach-Object { $_.objects } | Where-Object { $_.key -eq $step.Key }) | Select-Object -First 1
                    if ($record) { & $write "objects/$($step.Id).json" ($store.ReadObject([string]$record.sha256)) }
                }
            }

            $context = Get-MgContext
            $environment = [ordered]@{
                maesterVersion    = [string]$ExecutionContext.SessionState.Module.Version
                engineVersion     = [string][Maester.Engine.Backup.Restore.MtRestorePlan].Assembly.GetName().Version
                powershellVersion = [string]$PSVersionTable.PSVersion
                os                = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
                authType          = if ($context) { [string]$context.AuthType } else { $null }
                scopes            = if ($context) { @($context.Scopes) } else { @() }
                recipesInModule   = @($recipes.Keys | Sort-Object)
            }
            & $write 'environment.json' ($environment | ConvertTo-Json -Depth 5)

            $states = [Maester.Engine.Backup.Restore.MtRestoreJournal]::StepStates($store, $plan.PlanId)
            $failed = @($plan.Steps | Where-Object { $states.ContainsKey($_.Id) -and $states[$_.Id].Status -in 'failed', 'verifyFailed' })
            $blocked = @($plan.Steps | Where-Object Action -EQ 'blocked')
            $lines = [System.Collections.Generic.List[string]]::new()
            $lines.Add('# Maester Backup restore diagnostic')
            $lines.Add('')
            $lines.Add("A Maester Backup restore (plan $($plan.PlanId)) did not finish. Help me find the cause and fix it.")
            $lines.Add('')
            $lines.Add('## What went wrong')
            $lines.Add('')
            foreach ($step in $failed) {
                $e = $states[$step.Id]
                $lines.Add("- Step $($step.Id) ($($step.Action) $($step.Type) $($step.Name)): $($e.Status). $($e.Message)")
                if ($e.Request) { $lines.Add("  - Request: $($e.Request), HTTP $($e.HttpStatus)") }
                if ($e.Properties) { $lines.Add("  - Properties that still differ: $($e.Properties -join ', ')") }
            }
            foreach ($step in $blocked) { $lines.Add("- Step $($step.Id) ($($step.Type) $($step.Name)) is blocked: $($step.Reason)") }
            if ($failed.Count -eq 0 -and $blocked.Count -eq 0) { $lines.Add('- No step failed or is blocked; the run may not have finished. See journal.ndjson.') }
            $lines.Add('')
            $lines.Add('## The files')
            $lines.Add('')
            $lines.Add('- plan.json: the restore plan. Each step has an action (update, create, undelete, children), the requests it sends and the steps it needs.')
            $lines.Add('- journal.ndjson: one line per step event, with the HTTP status and Microsoft Graph error body of each request that failed.')
            $lines.Add('- recipes/: the restore recipe of each type: paths, write permissions, readOnly and createOnly properties, dependencies.')
            $lines.Add('- catalogue/: the backup catalogue entry of each type: how it is read and which properties are volatile.')
            if (-not $ExcludeObjects) { $lines.Add('- objects/<step>.json: the backed-up object each step restores (its envelope and the object).') }
            $lines.Add('- environment.json: the Maester, engine and PowerShell versions and how the session signed in.')
            $lines.Add('')
            $lines.Add('## What to do')
            $lines.Add('')
            $lines.Add('1. Read the failing request and Graph''s error in journal.ndjson, and the body in plan.json.')
            $lines.Add('2. Check the Microsoft Graph documentation of the type for that request: a property Graph does not accept in a write belongs in the recipe''s readOnly (or createOnly when it can be set only on create), a property Graph fills itself in serverDefaults, an array Graph reorders in unorderedArrays.')
            $lines.Add('3. If the error is a permission (403), compare environment.json scopes with the recipe''s permissions.')
            $lines.Add('4. Propose the change to the recipe (powershell/assets/backup/restore/<service>/<type>/recipe.json in github.com/maester365/maester) and a regression scenario named issue-<number>-<what> with the Graph responses that reproduce it, as the maester-restore-recipe skill describes.')
            $lines.Add('')
            $lines.Add('The tenant id and email addresses in these files were replaced with placeholders.')
            & $write 'PROMPT.md' ($lines -join "`n")

            if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
            Compress-Archive -Path (Join-Path $folder '*') -DestinationPath $zipPath
        } finally {
            Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Information "Wrote $zipPath. Read it before you share it; give it to your AI assistant or attach it to a GitHub issue." -InformationAction Continue
        Get-Item -LiteralPath $zipPath
    }
}
