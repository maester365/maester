function Get-MtRestoreLiveSource {
    <#
    .SYNOPSIS
    Internal: Builds the functions the restore engine uses to read the tenant: the planner's live source and the runner's
    read-back.

    .DESCRIPTION
    The engine never calls Graph itself. It is given functions: read a live object (Read-MtRestoreLiveObject), read a
    soft-deleted one (Read-MtRestoreDeletedObject) and find live objects by name. Each read is uncached. Returns an
    object with LiveSource (MtRestoreLiveSource, for MtRestorePlanner) and GetLive (the function MtRestoreRunner reads
    back with).

    .EXAMPLE
    $live = Get-MtRestoreLiveSource -Recipes (Get-MtRestoreRecipe)

    Returns the live source for a plan and the read-back function for a run.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The restore recipes, by type (Get-MtRestoreRecipe).
        [Parameter(Mandatory)]
        [object] $Recipes
    )

    # The functions are called from the engine, outside this module's scope, so they keep the commands they call.
    $readLive = ${function:Read-MtRestoreLiveObject}
    $readDeleted = ${function:Read-MtRestoreDeletedObject}
    $transport = ${function:Invoke-MtGraphTransport}
    $entries = @{}
    # Every catalogue type, not only those with a recipe: the planner also checks that the objects an object names
    # (users, terms of use, authentication strengths) exist.
    foreach ($entry in @(Get-MtBackupCatalogue)) { $entries[[string]$entry.type] = $entry }
    $recipeTable = $Recipes

    $getLive = [System.Func[string, string, string]] {
        param([string] $type, [string] $key)
        $entry = $entries[$type]
        if (-not $entry) { throw "The backup catalogue has no entry for $type." }
        $json = & $readLive -Entry $entry -Key $key
        if ($json) { [string]$json } else { $null }
    }.GetNewClosure()

    $getDeleted = [System.Func[string, string, string]] {
        param([string] $type, [string] $key)
        $recipe = $recipeTable[$type]
        if (-not $recipe) { return $null }
        $select = if ($entries[$type]) { [string[]]@($entries[$type].source.select | Where-Object { $_ }) } else { @() }
        $json = & $readDeleted -Recipe $recipe -Key $key -Select $select
        if ($json) { [string]$json } else { $null }
    }.GetNewClosure()

    $findByName = [System.Func[string, string, string[]]] {
        param([string] $type, [string] $name)
        $recipe = $recipeTable[$type]
        # Cmdlet types: a New- with a name that is taken fails, which the run reports.
        if (-not $recipe -or $recipe.Singleton -or $recipe.IsCmdlet) { return [string[]]@() }
        $filter = [uri]::EscapeDataString("displayName eq '$($name.Replace("'", "''"))'")
        try {
            $page = & $transport -Method GET -Uri "$($recipe.ApiVersion)/$($recipe.ListPath.TrimStart('/'))?`$filter=$filter&`$select=id,displayName" -OutputType Json | ConvertFrom-Json
            return [string[]]@($page.value | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 5 })
        } catch {
            return [string[]]@()
        }
    }.GetNewClosure()

    $source = [Maester.Engine.Backup.Restore.MtRestoreLiveSource]::new()
    $source.GetLive = $getLive
    $source.GetDeleted = $getDeleted
    $source.FindByName = $findByName
    [pscustomobject]@{ LiveSource = $source; GetLive = $getLive }
}
