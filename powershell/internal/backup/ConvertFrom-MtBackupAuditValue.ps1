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
        $fromJson = @{ Depth = 100; NoEnumerate = $true; ErrorAction = 'Stop' }
        if ((Get-Command -Name ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $fromJson.DateKind = 'String' }
        try {
            return , (ConvertFrom-Json -InputObject $text @fromJson)
        } catch {
            return $Value
        }
    }
    return $Value
}
