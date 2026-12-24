function Test-MtTier0GroupProtection {
    <#
    .SYNOPSIS
    Reports Tier 0 group references whose membership is not restricted to privileged administrators.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $References,
        [Parameter(Mandatory)]
        [string] $Coverage
    )

    if ($References.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result "No applicable group references. $Coverage"
        return
    }

    $ids = @($References.GroupId | Sort-Object -Unique)
    $properties = 'id', 'displayName', 'isAssignableToRole', 'isManagementRestricted', 'groupTypes', 'onPremisesSyncEnabled', 'securityEnabled', 'mailEnabled'
    $groups = @{}
    foreach ($group in Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId $ids -Select $properties -ErrorAction Stop) {
        if (-not $group.id -or $group.groupTypes -isnot [System.Collections.IList] -or
            $group.securityEnabled -isnot [bool] -or $group.mailEnabled -isnot [bool] -or
            ($null -ne $group.isAssignableToRole -and $group.isAssignableToRole -isnot [bool]) -or
            ($null -ne $group.isManagementRestricted -and $group.isManagementRestricted -isnot [bool])) {
            throw 'Graph returned incomplete group protection properties.'
        }
        $groups[$group.id] = $group
    }

    $links = (Get-MtPortalLinkTemplate).LinkTemplates
    $rows = foreach ($reference in $References | Sort-Object GroupId, Use -Unique) {
        $group = $groups[$reference.GroupId]
        if (-not $group) { throw "Could not read group $($reference.GroupId)." }
        $reasons = @(
            if ($group.onPremisesSyncEnabled) { 'Synchronized from on-premises' }
            if ($group.groupTypes -contains 'DynamicMembership') { 'Dynamic membership' }
            if (-not $group.isAssignableToRole) {
                if ($group.mailEnabled -or -not $group.securityEnabled -or $group.groupTypes -contains 'Unified') {
                    'Group type does not support an RMAU'
                } elseif (-not $group.isManagementRestricted) {
                    'Outside an RMAU'
                }
            }
        )
        if ($reasons.Count -eq 0) { continue }
        $name = Get-MtSafeMarkdown ($group.displayName ?? $group.id)
        $use = Get-MtSafeMarkdown $reference.Use
        "| [$name]($($links.Groups -f $group.id)) | $use | $($reasons -join '; ') |"
    }

    if (-not $rows) {
        Add-MtTestResultDetail -Result "Well done. All $($ids.Count) referenced groups have restricted membership management. $Coverage"
        return $true
    }
    $result = @(
        "Replace or restrict the following groups used for Tier 0 access. $Coverage"
        ''
        '| Group | Used for | Reason |'
        '| --- | --- | --- |'
        $rows
    )
    Add-MtTestResultDetail -Result ($result -join "`n")
    return $false
}
