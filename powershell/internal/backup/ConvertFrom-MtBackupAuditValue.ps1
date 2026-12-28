function ConvertFrom-MtBackupAuditValue {
    <#
    .SYNOPSIS
    Internal: An old or new value of an audit event, as the value it holds.

    .DESCRIPTION
    Audit events give every value as text. Entra writes JSON text ("[\"x\"]", "\"Enabled\"", "{...}"); Intune writes
    plain text, and <null> for no value. JSON objects, lists and strings are that value; true and false (and Intune's
    True and False) are booleans; null, <null> and empty text are $null. Numbers and other text stay text, because an
    Intune id such as a scope tag "0" is text in the backed-up object. Strings that look like dates stay text.

    .EXAMPLE
    ConvertFrom-MtBackupAuditValue -Value '["fa4efa4e-0000-4000-8000-000000000001"]'

    Returns a list with one id.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]], [bool], [string])]
    param(
        # The text the audit event gives.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Value
    )

    if ([string]::IsNullOrEmpty($Value) -or $Value -eq '<null>') { return $null }
    $text = $Value.Trim()
    # Booleans and null, in JSON or as Intune writes them (True, False). Numbers stay text: an Intune id such as a scope
    # tag "0" is text in the backed-up object.
    if ($text -eq 'true') { return $true }
    if ($text -eq 'false') { return $false }
    if ($text -ceq 'null') { return $null }
    if ($text[0] -in '{', '[', '"') {
        try {
            return , (ConvertFrom-MtBackupAuditJsonText -Json $text)
        } catch {
            return $Value
        }
    }
    return $Value
}
