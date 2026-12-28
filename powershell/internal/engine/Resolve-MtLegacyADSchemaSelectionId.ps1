function Resolve-MtLegacyADSchemaSelectionId {
    <#
    .SYNOPSIS
    Replaces exact retired AD schema selection IDs with their registered successors.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()] [string[]] $Pattern = @()
    )

    $replacements = $null
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($id in $Pattern) {
        if (-not $id) { continue }
        $resolved = $id
        if ($id.StartsWith('AD-SCH-', [System.StringComparison]::OrdinalIgnoreCase) -and -not $id.Contains('*')) {
            if ($null -eq $replacements) {
                $replacements = @{}
                foreach ($entry in (Get-MtLegacyIdTable).Entries) {
                    if ($entry.Rule -eq 'manual' -and $entry.LegacyId -like 'AD-SCH-*' -and $entry.CurrentId -like 'AD-SCH-*') {
                        $replacements[$entry.LegacyId] = $entry.CurrentId
                    }
                }
            }
            if ($replacements.ContainsKey($id)) { $resolved = $replacements[$id] }
        }
        if ($seen.Add($resolved)) { $resolved }
    }
}
