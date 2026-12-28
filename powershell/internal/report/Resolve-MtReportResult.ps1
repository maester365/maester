function Resolve-MtReportResult {
    <#
    .SYNOPSIS
    Unwraps the single result returned by Import-MtMaesterResult for a report or notification.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [psobject] $Result
    )

    # An already merged result is one object, even when its Tenants property holds several entries.
    if ($Result -is [array]) {
        if ($Result.Length -eq 0) {
            throw 'No valid Maester results were imported.'
        }
        if ($Result.Length -gt 1) {
            throw 'Expected one Maester result. Use Merge-MtMaesterResult to combine multiple results first.'
        }
        return $Result[0]
    }

    return $Result
}
