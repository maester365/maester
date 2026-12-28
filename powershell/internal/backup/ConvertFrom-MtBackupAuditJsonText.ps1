function ConvertFrom-MtBackupAuditJsonText {
    <#
    .SYNOPSIS
    Internal: The value JSON text holds, with every string kept as the text it is.

    .DESCRIPTION
    ConvertFrom-Json turns strings that look like dates into DateTime values on PowerShell 7.4 (-DateKind, which keeps
    them as strings, came in 7.5). Audit history keeps values as the audit log gave them, so it parses JSON with
    System.Text.Json instead: objects become PSCustomObjects with their properties in order, lists become arrays,
    numbers become Int32, Int64 or Double, and strings stay strings on every PowerShell version.

    .EXAMPLE
    ConvertFrom-MtBackupAuditJsonText -Json '{"startDateTime":"2026-01-02T03:04:05.1200000+02:00"}'

    Returns an object whose startDateTime is the text 2026-01-02T03:04:05.1200000+02:00.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]], [pscustomobject], [string], [bool], [int], [long], [double])]
    param(
        # The JSON text. Text that is not JSON throws.
        [Parameter(Mandatory)]
        [string] $Json
    )

    $document = [System.Text.Json.JsonDocument]::Parse($Json)
    try {
        return , (ConvertFrom-MtBackupAuditJsonElement -Element $document.RootElement)
    } finally {
        $document.Dispose()
    }
}
