function Get-MtUnregisteredDeviceFilterResult {
    <#
    .SYNOPSIS
    Evaluates a Conditional Access device filter for an unregistered device. Returns null for an unknown rule.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([string] $Rule)

    # Consume a whole comparison, including quoted operators, or one grouping token. Never execute rule text.
    $quoted = '"(?:[^"\\]|\\.)*"'
    $list = '\[\s*' + $quoted + '(?:\s*,\s*' + $quoted + ')*\s*\]'
    $property = 'deviceId|displayName|deviceOwnership|enrollmentProfileName|isCompliant|manufacturer|mdmAppId|model|operatingSystem(?:Version)?|physicalIds|profileType|systemLabels|trustType|extensionAttribute(?:1[0-5]|[1-9])'
    $comparison = "device\.($property)\s+-(eq|ne|(?:not)?(?:startsWith|endsWith|contains|in))\s+($quoted|$list|null|true|false)"
    $tokens = [regex]::new("\G\s*(?:(\(|\)|-and\b|-or\b)|$comparison)", 'IgnoreCase, CultureInvariant')
    $Rule = $Rule.Trim()
    $stack = [System.Collections.Generic.Stack[object]]::new()
    # Each level is an OR of AND terms. Even a decisive term must not hide a later parse error.
    $any, $term, $needValue, $offset = $false, $true, $true, 0
    foreach ($token in $tokens.Matches($Rule)) {
        $offset += $token.Length
        $symbol = $token.Groups[1].Value
        if ($symbol -eq '(' -and $needValue) {
            $stack.Push(@($any, $term))
            $any, $term = $false, $true
        } elseif ($symbol -eq ')' -and !$needValue -and $stack.Count) {
            $value = $any -or $term
            $any, $term = $stack.Pop()
            $term = $term -and $value
        } elseif ($symbol -in '-and', '-or' -and !$needValue) {
            if ($symbol -eq '-or') {
                $any = $any -or $term
                $term = $true
            }
            $needValue = $true
        } elseif (!$symbol -and $needValue) {
            $name, $op, $literal = $token.Groups[2..4].Value
            if ($name -in 'deviceOwnership', 'profileType', 'trustType' -and $op -notin 'eq', 'ne') { return $null }
            if ($name -in 'physicalIds', 'systemLabels' -and $op -notin 'contains', 'notContains') { return $null }
            if ($name -in 'deviceId', 'mdmAppId' -and $op -notin 'eq', 'ne', 'in', 'notIn') { return $null }
            if (($op -in 'in', 'notIn') -ne $literal.StartsWith('[')) { return $null }
            # Microsoft documents every property as null for an unregistered device, but sign-in logs show isCompliant as False.
            if ($name -eq 'isCompliant') {
                if ($op -notin 'eq', 'ne' -or $literal -notin 'true', 'false', '"true"', '"false"', 'null') { return $null }
                $equal = $literal -in 'false', '"false"'
            } else {
                if ($literal -in 'true', 'false' -or ($literal -eq 'null' -and $op -notin 'eq', 'ne')) { return $null }
                $equal = $literal -eq 'null'
            }
            $negative = $op -eq 'ne' -or $op -like 'not*'
            $term = $term -and ($equal -xor $negative)
            $needValue = $false
        } else { return $null }
    }
    if ($needValue -or $stack.Count -or $offset -ne $Rule.Length) { return $null }
    return $any -or $term
}
