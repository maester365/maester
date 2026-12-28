function ConvertFrom-MtBackupAuditValue {
    <#
    .SYNOPSIS
    Internal: An old or new value of an audit event, as the value it holds.

    .DESCRIPTION
    Audit events give every value as text. Entra writes JSON text ("[\"x\"]", "\"Enabled\"", "{...}"); Intune writes
    plain text, and <null> for no value. Text that parses as JSON is that JSON (an object, a list, a string, a number,
    a boolean); <null> and empty text are $null; other text stays text.

    .EXAMPLE
    ConvertFrom-MtBackupAuditValue -Value '["fa4efa4e-0000-4000-8000-000000000001"]'

    Returns a list with one id.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The text the audit event gives.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Value
    )

    if ([string]::IsNullOrEmpty($Value) -or $Value -eq '<null>') { return $null }
    $first = $Value.TrimStart()[0]
    if ($first -in '{', '[', '"') {
        try {
            return , (ConvertFrom-Json -InputObject $Value -Depth 100 -NoEnumerate -ErrorAction Stop)
        } catch {
            return $Value
        }
    }
    return $Value
}
