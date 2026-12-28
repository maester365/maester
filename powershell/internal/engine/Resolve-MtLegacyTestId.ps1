function Resolve-MtLegacyTestId {
    <#
    .SYNOPSIS
    Returns the current ID of a built-in test that was renamed, from its previous ID.

    .DESCRIPTION
    Looks the ID up in Maester.LegacyIds.json and returns the current ID when a maintainer recorded the
    rename (Rule 'manual', from build/golden/native-test-replacements/ or the generator's overrides) or it
    is a known prefix rename (Rule 'prefix', such as MS. to CISA.MS.). Matches made only from a title or a
    function name are guesses, and a retired test has no current ID, so neither is returned.

    Returns nothing for a wildcard pattern or an ID with no such entry.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Id
    )

    if (-not $Id -or [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($Id)) { return }
    if (-not $script:__MtLegacyTestIdMap) {
        $map = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in @((Get-MtLegacyIdTable).Entries)) {
            if ($entry.Rule -in 'manual', 'prefix' -and $entry.LegacyId -and $entry.CurrentId -and $entry.CurrentId -ne 'retired') {
                $map[[string]$entry.LegacyId] = [string]$entry.CurrentId
            }
        }
        $script:__MtLegacyTestIdMap = $map
    }
    $current = $null
    if ($script:__MtLegacyTestIdMap.TryGetValue($Id, [ref]$current)) { $current }
}
