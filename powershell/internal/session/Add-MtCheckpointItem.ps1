function Add-MtCheckpointItem {
    <#
    .SYNOPSIS
    Internal: Saves a finished step in the checkpoint of a run or a backup.

    .DESCRIPTION
    The value is kept with PSSerializer, which gives back the same text, numbers, lists and dictionaries. A step that
    cannot be saved (a full disk) never stops the run: it warns once, and later steps are not saved either.

    .EXAMPLE
    Add-MtCheckpointItem -Checkpoint $checkpoint -Id 'entra/named-location-policy' -Value @{ Record = $typeRecord }

    Saves how a type was backed up.
    #>
    [CmdletBinding()]
    param(
        # From Open-MtCheckpoint.
        [Parameter(Mandatory)]
        [hashtable] $Checkpoint,

        # The ID of the step: a test or a backup type.
        [Parameter(Mandatory)]
        [string] $Id,

        # What is needed to use the step without running it again.
        [Parameter(Mandatory)]
        [object] $Value
    )

    if ($Checkpoint.Failed) { return }
    try {
        $text = [System.Management.Automation.PSSerializer]::Serialize($Value, 20)
        # What a test wrote can hold an access token: it is taken out here, as it is from every report.
        if ($Checkpoint.Kind -eq 'run') { $text = ConvertTo-MtRedactedSecret -Content $text }
        Write-MtCheckpointLine -Checkpoint $Checkpoint -Value ([ordered]@{ id = $Id; value = $text })
    } catch {
        $Checkpoint.Failed = $true
        Write-Warning "The progress could not be saved to '$($Checkpoint.Path)': $($_.Exception.Message) The run goes on, but if it stops it continues from an earlier step."
    }
}
