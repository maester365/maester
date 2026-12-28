function Format-AdsecResult {
    <#
    .SYNOPSIS
    Builds the markdown result of a check: a summary line and a table of the objects found, capped at a
    number of rows.

    .DESCRIPTION
    Values come from the directory, so each cell is escaped with Get-MtSafeMarkdown: a name cannot break the
    table or show as a link, an image or HTML in the report. The row cap comes from the ADSEC.MaxRows setting
    (default 50).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Summary,

        [object[]] $Rows = @(),

        # The columns to show, in order. By default, the properties of the first row.
        [string[]] $Columns
    )

    $Rows = @($Rows | Where-Object { $null -ne $_ })
    $text = [System.Text.StringBuilder]::new()
    [void]$text.AppendLine($Summary)
    if ($Rows.Count -eq 0) { return $text.ToString() }

    if (-not $Columns) { $Columns = @($Rows[0].PSObject.Properties.Name) }
    $maxRows = [int](Get-MtSetting -Name 'ADSEC.MaxRows' -Default 50)
    if ($maxRows -lt 1) { $maxRows = 50 }

    [void]$text.AppendLine()
    [void]$text.AppendLine('| ' + ($Columns -join ' | ') + ' |')
    [void]$text.AppendLine('|' + (' --- |' * $Columns.Count))
    foreach ($row in ($Rows | Select-Object -First $maxRows)) {
        $cells = foreach ($column in $Columns) {
            $value = $row.$column
            $cell = if ($value -is [array]) { $value -join ', ' } else { [string]$value }
            Get-MtSafeMarkdown -Text $cell
        }
        [void]$text.AppendLine('| ' + ($cells -join ' | ') + ' |')
    }
    if ($Rows.Count -gt $maxRows) {
        [void]$text.AppendLine()
        [void]$text.AppendLine("Showing $maxRows of $($Rows.Count). Set ADSEC.MaxRows to show more.")
    }
    return $text.ToString()
}
