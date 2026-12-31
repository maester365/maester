function Remove-MtRestoreEvalObject {
    <#
    .SYNOPSIS
    Internal: Deletes a test object a restore eval created, and empties it from the recycle bin.

    .DESCRIPTION
    Refuses any object whose display name does not start with MaesterRestoreEval-, so the eval can never delete an
    object it did not create. The object is deleted when it is in the tenant, then deleted for good with the recipe's
    eval.purgePath when it is in the recycle bin (Graph can take more than a minute to show it there; it waits up to
    -WaitSeconds). An Exchange Online or Security & Compliance test object is removed with the recipe's Remove- cmdlet.
    Returns the problems it met, or nothing.

    .EXAMPLE
    Remove-MtRestoreEvalObject -Recipe $recipe -Key $id

    Deletes the test object and empties it from the recycle bin.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string[]])]
    param(
        # The type's restore recipe (MtRestoreRecipe).
        [Parameter(Mandatory)]
        [object] $Recipe,

        # The key of the test object.
        [Parameter(Mandatory)]
        [string] $Key,

        # How long to wait for a deleted object to show in the recycle bin.
        [Parameter()]
        [int] $WaitSeconds = 120
    )

    $prefix = [Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix
    $nameProperty = if ($Recipe.Eval -and $Recipe.Eval.NameProperty) { [string]$Recipe.Eval.NameProperty } else { 'displayName' }
    if ($Recipe.IsCmdlet) {
        # Exchange Online and Security & Compliance: no recycle bin; read it, check its name, run the Remove- cmdlet.
        $problems = [System.Collections.Generic.List[string]]::new()
        if (-not $Recipe.Commands.Remove) { return [string[]]@("The recipe for $($Recipe.Type) has no commands.remove, so the eval cannot remove $Key.") }
        $entry = Get-MtBackupCatalogue -Type $Recipe.Type
        $current = Read-MtRestoreLiveObject -Entry $entry -Key $Key
        if (-not $current) { return [string[]]@() }
        $currentName = ([string]($current | ConvertFrom-Json).$nameProperty) -replace '^Tag:', ''
        if (-not $currentName.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
            throw "Refusing to delete $($Recipe.Type) $Key ('$currentName'): it is not a $prefix test object."
        }
        if ($PSCmdlet.ShouldProcess("$($Recipe.Type) $Key", 'Delete test object')) {
            $parameters = @{ $Recipe.IdentityParameter = $Key } | ConvertTo-Json -Compress
            $answer = Invoke-MtRestoreCommand -Endpoint $Recipe.Endpoint -Command $Recipe.Commands.Remove -Parameters $parameters
            if ($answer.Status -ge 300 -and $answer.Status -ne 404) { $problems.Add("The service refused to delete $($Recipe.Type) $Key ($($answer.Status)): $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($answer.Body))") }
        }
        return [string[]]$problems.ToArray()
    }
    $api = [string]$Recipe.ApiVersion
    $itemPath = $Recipe.PathFor($Key)
    $purgePath = if ($Recipe.Eval -and $Recipe.Eval.PurgePath) { $Recipe.Eval.PurgePath.Replace('{id}', [uri]::EscapeDataString($Key)) } else { $null }
    $problems = [System.Collections.Generic.List[string]]::new()
    $deletedHere = $false

    # Which name does it have, in the tenant or in the recycle bin? Never touch an object that is not a test object.
    # Just after a restore, a replica can still answer 404: read three times before taking the object as gone. The read
    # has no $select, because some types refuse one (authentication strengths answer 400).
    $live = $null
    for ($attempt = 1; $attempt -le 3 -and -not $live; $attempt++) {
        try { $live = Invoke-MtGraphTransport -Method GET -Uri "$api/$($itemPath.TrimStart('/'))" -OutputType PSObject } catch {
            if (-not (Get-MtBackupGraphError -ErrorRecord $_).NotFound) { $problems.Add("Could not read $($Recipe.Type) $Key`: $($_.Exception.Message)"); return [string[]]$problems.ToArray() }
            if ($attempt -lt 3) { Start-Sleep -Seconds 2 }
        }
    }
    if ($live) {
        if (-not ([string]$live.$nameProperty).StartsWith($prefix, [System.StringComparison]::Ordinal)) {
            throw "Refusing to delete $($Recipe.Type) $Key ('$($live.$nameProperty)'): it is not a $prefix test object."
        }
        if ($PSCmdlet.ShouldProcess("$($Recipe.Type) $Key", 'Delete test object')) {
            $response = Send-MtRestoreRequest -Method DELETE -Path $itemPath -ApiVersion $api
            $deletedHere = $response.Status -lt 300
            if ($response.Status -ge 300 -and $response.Status -ne 404) { $problems.Add("Graph refused to delete $($Recipe.Type) $Key ($($response.Status)): $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($response.Body))") }
        }
    }
    if (-not $purgePath) { return [string[]]$problems.ToArray() }

    # Directory replicas disagree for a while after a delete: a read can miss an object that is there, or still show
    # one that is gone, and a DELETE can answer 404 for an object a read still shows. So the object counts as emptied
    # only after three 404 reads in a row, and a DELETE is sent again while reads show it.
    $deadline = [datetime]::UtcNow.AddSeconds($WaitSeconds)
    $emptied = $false
    $absent = 0
    while ($true) {
        $deleted = $null
        try { $deleted = Invoke-MtGraphTransport -Method GET -Uri "$api/$($purgePath.TrimStart('/'))" -OutputType PSObject } catch {
            if (-not (Get-MtBackupGraphError -ErrorRecord $_).NotFound) { $problems.Add("Could not read the recycle bin entry $purgePath`: $($_.Exception.Message)"); return [string[]]$problems.ToArray() }
        }
        if ($deleted) {
            $absent = 0
            if (-not ([string]$deleted.$nameProperty).StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                throw "Refusing to empty $purgePath ('$($deleted.$nameProperty)') from the recycle bin: it is not a $prefix test object."
            }
            if (-not $PSCmdlet.ShouldProcess($purgePath, 'Delete test object for good')) { return [string[]]$problems.ToArray() }
            $response = Send-MtRestoreRequest -Method DELETE -Path $purgePath -ApiVersion $api
            if ($response.Status -ge 300 -and $response.Status -ne 404) {
                $problems.Add("Graph refused to empty $($Recipe.Type) $Key from the recycle bin ($($response.Status)): $(([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($response.Body)).TrimEnd('.')). It is emptied by itself after 30 days, or delete it in the admin center.")
                return [string[]]$problems.ToArray()
            }
            $emptied = $true
        } else {
            $absent++
            # Never seen in the recycle bin and not deleted here: a type the recycle bin does not keep, or gone already.
            if (-not $live -and -not $emptied -and $absent -ge 3) { return [string[]]$problems.ToArray() }
            if ($emptied -and $absent -ge 3) { return [string[]]$problems.ToArray() }
        }
        if ([datetime]::UtcNow -ge $deadline) {
            if ($emptied) { $problems.Add("$($Recipe.Type) $Key was emptied from the recycle bin but Graph still lists it there; check again later.") }
            elseif ($deletedHere) { $problems.Add("$($Recipe.Type) $Key was deleted but did not show in the recycle bin within $WaitSeconds seconds, so it was not emptied from it; it is emptied by itself after 30 days.") }
            return [string[]]$problems.ToArray()
        }
        Start-Sleep -Seconds 2
    }
}
