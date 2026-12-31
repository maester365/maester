function Format-MtRestoreRecipeCredit {
    <#
    .SYNOPSIS
    Internal: One line that names who wrote and last tested a restore recipe, for the restore plan's output.

    .DESCRIPTION
    Every recipe that ships with Maester names its author, and the people who tested it live, in its credits
    (https://maester.dev/docs/backup/restore#credits). New-MtRestorePlan prints this line for each type in a plan, so the
    people who restore with a recipe see who made it possible. Returns nothing for a recipe without credits.

    .EXAMPLE
    Format-MtRestoreRecipeCredit -Recipe (Get-MtRestoreRecipe)['entra/named-location']

    Returns "Restore recipe for entra/named-location by @merill." or, once it has been tested live,
    "Restore recipe for entra/named-location by @merill, last tested live by @jdoe on 2027-01-12."
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # A recipe from Get-MtRestoreRecipe.
        [Parameter(Mandatory)]
        [object] $Recipe
    )

    $credits = $Recipe.Credits
    if (-not $credits -or -not $credits.Author) { return }
    $line = "Restore recipe for $($Recipe.Type) by @$($credits.Author)"
    $tested = @($credits.TestedBy | Where-Object { $_ } | Sort-Object -Property Date) | Select-Object -Last 1
    if ($tested) {
        $line += ", last tested live by @$($tested.Github) on $($tested.Date)"
    } else {
        $line += ', not tested live yet (see https://maester.dev/docs/backup/restore-coverage#help-us-restore-more)'
    }
    "$line."
}
