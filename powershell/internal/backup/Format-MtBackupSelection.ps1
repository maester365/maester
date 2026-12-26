function Format-MtBackupSelection {
    <#
    .SYNOPSIS
    Internal: Returns a short text that says what a backup run selected, from the selection in its manifest.

    .DESCRIPTION
    Backup-MtTenant records what a run selected in the manifest's selection: all (-All), type (the -Type values as
    given), service (-Service) and cloudUsersAndGroupsOnly. This returns the text Backup-MtTenant and Get-MtBackup show
    for it: All for -All, the -Type values for -Type (such as "Config, Users"), and Config for a run with neither,
    followed by "; service entra" for -Service. A manifest with no selection (none written before it was added) is
    Config.

    .EXAMPLE
    Format-MtBackupSelection -Selection $manifest.selection

    Returns "Config, Users" for a run with -Type Config, Users.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The manifest's selection: an object or dictionary with all, type and service.
        [Parameter()]
        [AllowNull()]
        [object] $Selection
    )

    if ($null -eq $Selection) { return 'Config' }
    $text = if ($Selection.all -eq $true) {
        'All'
    } elseif (@($Selection.type | Where-Object { $_ }).Count -gt 0) {
        @($Selection.type | Where-Object { $_ }) -join ', '
    } else {
        'Config'
    }
    $services = @($Selection.service | Where-Object { $_ })
    if ($services.Count -gt 0) { $text = "$text; service $($services -join ', ')" }
    return $text
}
