function ConvertTo-MtAdConfigurationInventoryCell {
    [CmdletBinding()]
    [OutputType([string])]
    param($Value)

    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) { return '—' }
    # Get-MtSafeMarkdown escapes '|', '<', '>' and entity ampersands itself; HTML-encoding first
    # would make the report show the entities literally.
    Get-MtSafeMarkdown -Text ([string]$Value)
}
