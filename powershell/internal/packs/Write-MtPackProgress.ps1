function Write-MtPackProgress {
    <#
    .SYNOPSIS
    Shows what a pack command is doing now, in one progress bar, so a slow download or scan never looks like a hang.

    .DESCRIPTION
    Install-MtPack and Update-MtPack fetch, scan and save before they have anything to ask. Each step calls this
    with a short status. -Completed removes the bar, before a prompt and when the command ends.
    #>
    [CmdletBinding()]
    param(
        # What is happening now, such as 'Downloading contoso/maester-sample at v1.2.0'.
        [Parameter(Position = 0)] [string] $Status,
        # Removes the bar.
        [Parameter()] [switch] $Completed
    )

    # Text from a pack or a source is cleaned like everything else a pack supplies.
    $activity = if ($script:__MtPackActivity) { $script:__MtPackActivity } else { 'Maester Packs' }
    if ($Completed) {
        Write-Progress -Id 4207 -Activity $activity -Completed
        return
    }
    Write-Progress -Id 4207 -Activity $activity -Status (ConvertTo-MtPackSafeText -Text $Status -MaxLength 120)
}
