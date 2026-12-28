function ConvertFrom-MtServiceJson {
    <#
    .SYNOPSIS
    Turns the pages an Exchange Online or Security & Compliance REST call returned into objects shaped like
    the ExchangeOnlineManagement module's output.

    .DESCRIPTION
    The admin API marks typed values with annotations beside them: Prop@data.type (a .NET type name such as
    System.Guid) and Prop@odata.type (an OData type such as #Duration). The module uses them to type the
    values; this does the same and drops the annotations. Hashtables arrive as lists of {_key, _value}
    entries and come back as hashtables. Durations arrive as ISO 8601 text (P1D) and come back as TimeSpan.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $Page
    )

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($text in $Page) {
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        $json = $text | ConvertFrom-Json -Depth 100 -ErrorAction Stop
        $values = if ($json.PSObject.Properties['value']) { @($json.value) } else { @($json) }
        foreach ($value in $values) { $rows.Add((ConvertFrom-MtServiceJsonNode -Node $value)) }
    }
    return , $rows.ToArray()
}
