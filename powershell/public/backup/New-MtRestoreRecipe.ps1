function New-MtRestoreRecipe {
    <#
    .SYNOPSIS
    Writes a draft restore recipe for a Maester Backup type, from what the backup catalogue knows about it.

    .DESCRIPTION
    A restore recipe says how objects of one catalogue type are written back to the tenant (see
    https://maester.dev/docs/backup/restore). New-MtRestoreRecipe starts one for a type that has none: it takes the
    Graph paths and API version from the catalogue entry and its restore hints, guesses the write permissions from the
    read permissions, marks id, the volatile properties and the date properties read-only, and adds an eval section
    so Invoke-MtRestoreEval can test it in a test tenant.

    The draft is a starting point. Check every field against the Microsoft Graph documentation the recipe's notes
    link to, then test it with Invoke-MtRestoreEval. To use a recipe you are writing, put its folder in the
    MAESTER_RESTORE_RECIPE_PATH environment variable; New-MtRestorePlan, Invoke-MtRestore and Invoke-MtRestoreEval
    then load it. To share it, add it to powershell/assets/backup/restore/ in a pull request to maester365/maester.

    With -Author, the draft names you in its credits, which every recipe that ships with Maester needs: maester.dev
    credits you on its contributors page and restore coverage page, and New-MtRestorePlan names you.

    The maester-restore-recipe skill (Install-MtAgentSkill) walks an AI agent through the same steps.

    .EXAMPLE
    New-MtRestoreRecipe -Type entra/administrative-unit
    $env:MAESTER_RESTORE_RECIPE_PATH = (Resolve-Path ./restore-recipes).Path

    Writes ./restore-recipes/entra/administrative-unit/recipe.json and makes the restore commands load it.

    .EXAMPLE
    New-MtRestoreRecipe -Type entra/administrative-unit -Path ./powershell/assets/backup/restore -Author octocat

    In a clone of the Maester repository, writes the draft where the shipped recipes live, credited to octocat.

    .LINK
    https://maester.dev/docs/commands/New-MtRestoreRecipe
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        # The catalogue type, such as entra/administrative-unit.
        [Parameter(Mandatory, Position = 0)]
        [string] $Type,

        # The folder of recipes to write into, as <service>/<type>/recipe.json. Defaults to ./restore-recipes.
        [Parameter()]
        [string] $Path = './restore-recipes',

        # Your GitHub login, written as the recipe's credits.author.
        [Parameter()]
        [ValidatePattern('^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$', ErrorMessage = '{0} is not a GitHub login.')]
        [string] $Author,

        # Replace a recipe that is already there.
        [Parameter()]
        [switch] $Force
    )

    Assert-MtBackupEngine
    $entry = @(Get-MtBackupCatalogue -Type $Type | Where-Object { [string]$_.type -eq $Type })[0]
    if (-not $entry) { throw "The backup catalogue has no type '$Type'. Get-MtBackupCatalogue lists the types." }
    if ([string]$entry.source.kind -ne 'graph') { throw "$Type is not read from Microsoft Graph, and restore recipes only write to Graph so far." }
    Write-Verbose "Writing a draft restore recipe for $Type from its catalogue entry."

    $shipped = Get-MtRestoreRecipe
    if ($shipped.ContainsKey($Type)) { Write-Warning "Maester already has a restore recipe for $Type; the draft would replace it." }

    $source = $entry.source
    $singleton = [bool]$source.singleton
    $listPath = [string]$source.path
    $updatePath = [string]$entry.restore.update.path
    $createPath = [string]$entry.restore.create.path
    $itemPath = if ($singleton) { $listPath }
    elseif ($updatePath -and $updatePath.Contains('{id}')) { $updatePath }
    else { "$($listPath.TrimEnd('/'))/{id}" }

    $operations = @('update')
    if (-not $singleton -and $createPath) { $operations += 'create' }

    # A read permission X.Read.Y usually has a write twin X.ReadWrite.Y; the docs link says which one Graph needs.
    $permissions = @(foreach ($p in @($entry.permissions | Where-Object { $_ })) { ([string]$p) -replace '\.Read\.', '.ReadWrite.' }) | Select-Object -Unique

    $readOnly = [System.Collections.Generic.List[string]]::new()
    $readOnly.Add('id')
    foreach ($p in @($entry.volatile) + @($source.select | Where-Object { [string]$_ -like '*DateTime' })) {
        if ($p -and -not $readOnly.Contains([string]$p)) { $readOnly.Add([string]$p) }
    }

    $docs = [string]$entry.restore.docs
    $recipe = [ordered]@{ type = $Type }
    if ($Author) { $recipe.credits = [ordered]@{ author = $Author } }
    $recipe.apiVersion = [string]$source.apiVersion
    $recipe.listPath = $listPath
    $recipe.itemPath = $itemPath
    if ($singleton) { $recipe.singleton = $true }
    $recipe.operations = $operations
    $recipe.permissions = @($permissions)
    $recipe.readOnly = @($readOnly)
    $recipe.risk = 'medium'
    $recipe.notes = "Draft written by New-MtRestoreRecipe from the backup catalogue. Check every field against $(if ($docs) { $docs } else { 'the Microsoft Graph documentation' }), then test it with Invoke-MtRestoreEval."
    if (-not $singleton -and $createPath) {
        $recipe.eval = [ordered]@{
            create = [ordered]@{ displayName = '{name}' }
            change = [ordered]@{ displayName = '{name} changed' }
        }
    }

    $json = ConvertTo-Json -InputObject $recipe -Depth 10
    # The engine checks the draft the same way it checks a shipped recipe.
    $null = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($json)

    $service, $leaf = $Type.Split('/', 2)
    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $folder = Join-Path -Path (Join-Path -Path $root -ChildPath $service) -ChildPath $leaf
    $file = Join-Path -Path $folder -ChildPath 'recipe.json'
    if ((Test-Path -LiteralPath $file) -and -not $Force) { throw "There is already a recipe at $file. Use -Force to replace it." }
    if ($PSCmdlet.ShouldProcess($file, 'Write draft restore recipe')) {
        $null = New-Item -Path $folder -ItemType Directory -Force
        [System.IO.File]::WriteAllText($file, $json + "`n", [System.Text.UTF8Encoding]::new($false))
        Write-Information "Draft restore recipe: $file. Check it, then test it with Invoke-MtRestoreEval -Type $Type (with MAESTER_RESTORE_RECIPE_PATH set to $root)." -InformationAction Continue
        if (-not $Author) { Write-Information 'To share the recipe, add "credits": { "author": "<your GitHub login>" } (or run again with -Author), so maester.dev credits you.' -InformationAction Continue }
        Get-Item -LiteralPath $file
    }
}
