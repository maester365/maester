function Get-MtTier0GroupReference {
    <#
    .SYNOPSIS
    Extracts only groups from expanded Graph principals, Graph subject sets and Azure PIM approvers.
    #>
    [CmdletBinding()]
    param(
        [object[]] $Subjects,
        [Parameter(Mandatory)]
        [string] $Use
    )

    foreach ($subject in $Subjects) {
        $type = $subject.'@odata.type' ?? $subject.userType
        if (-not $type) { throw "Missing principal type for $Use." }
        if ($type -notin '#microsoft.graph.groupMembers', '#microsoft.graph.group', 'Group') { continue }
        $id = if ($type -eq '#microsoft.graph.groupMembers') {
            $subject.groupId ?? $subject.id
        } else {
            $subject.id
        }
        if (-not $id) { throw "Missing group ID for $Use." }
        [pscustomobject]@{ GroupId = $id; Use = $Use }
    }
}
