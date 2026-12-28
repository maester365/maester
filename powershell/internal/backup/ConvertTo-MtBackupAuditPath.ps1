function ConvertTo-MtBackupAuditPath {
    <#
    .SYNOPSIS
    Internal: The JSON path of a property an audit event names, in the form the backup diff uses ($.a.b[2].c).

    .DESCRIPTION
    Audit events name properties their own way. Intune writes PascalCase dotted names, with $Collection. in front of a
    list (PasswordMinimumLength, Target.GroupId, $Collection.RoleScopeTagIds[0]); Entra writes the property name
    (DisplayName, State). The path lower-cases the first letter of each name, so it matches the camelCase Graph
    property, and a list of plain values is one property: $Collection.RoleScopeTagIds[0] is $.roleScopeTagIds. A list
    of objects keeps its position ($Collection.Rules[1].Name is $.rules[1].name). Returns $null for a name it cannot
    read as a path.

    .EXAMPLE
    ConvertTo-MtBackupAuditPath -Name 'Target.GroupId'

    Returns $.target.groupId.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The property name the audit event gives.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Name
    )

    $text = $Name.Trim()
    if ($text.StartsWith('$Collection.', [System.StringComparison]::Ordinal)) {
        $text = $text.Substring('$Collection.'.Length)
        # A list of plain values: [n] at the end, with nothing after it, is the whole list.
        $text = [regex]::Replace($text, '\[\d+\]$', '')
    }
    if ([string]::IsNullOrEmpty($text)) { return $null }
    $segments = $text.Split('.')
    $path = [System.Text.StringBuilder]::new('$')
    foreach ($segment in $segments) {
        $match = [regex]::Match($segment, '^([A-Za-z_@][\w@-]*)((?:\[\d+\])*)$')
        if (-not $match.Success) { return $null }
        $word = $match.Groups[1].Value
        $word = $word.Substring(0, 1).ToLowerInvariant() + $word.Substring(1)
        $null = $path.Append('.').Append($word).Append($match.Groups[2].Value)
    }
    return $path.ToString()
}
