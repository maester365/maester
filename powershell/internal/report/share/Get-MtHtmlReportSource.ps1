function Get-MtHtmlReportSource {
    <#
    .SYNOPSIS
    Reads which tenant an HTML report made by Get-MtHtmlReport is about, and when it ran.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The report's HTML.
        [Parameter(Mandatory)]
        [string] $Html
    )

    $problem = "This isn't an HTML report made by Maester 3.0 or later. Run Invoke-Maester again and use its HTML report."
    $element = [regex]::Match($Html, '<script\b[^>]*\bid="maester-report-data"[^>]*\bdata-encoding="gzip\+base64"[^>]*>(?<data>[^<]+)</script>')
    if (-not $element.Success) { throw $problem }

    $reader = $null
    try {
        $stream = [System.IO.MemoryStream]::new([System.Convert]::FromBase64String($element.Groups['data'].Value))
        $gzip = [System.IO.Compression.GZipStream]::new($stream, [System.IO.Compression.CompressionMode]::Decompress)
        $reader = [System.IO.StreamReader]::new($gzip, [System.Text.Encoding]::UTF8)
        $document = [System.Text.Json.JsonDocument]::Parse($reader.ReadToEnd())
    } catch {
        throw $problem
    } finally {
        if ($reader) { $reader.Dispose() }
    }

    try {
        # Only these fields are read, so a large report's results are never turned into objects.
        $values = @{}
        foreach ($property in $document.RootElement.EnumerateObject()) {
            if ($property.Name -eq 'Tenants') { throw 'This report holds more than one tenant. Lock the report of one tenant at a time.' }
            if ($property.Name -in 'TenantId', 'TenantName', 'ExecutedAt' -and $property.Value.ValueKind -eq 'String') {
                $values[$property.Name] = $property.Value.GetString()
            }
        }
    } finally {
        $document.Dispose()
    }

    $tenantId = [guid]::Empty
    if (-not [guid]::TryParse($values.TenantId, [ref]$tenantId)) {
        throw "This report doesn't say which tenant it is about. Connect to Microsoft Graph with Connect-Maester and run Invoke-Maester again."
    }
    $executedAt = [System.DateTimeOffset]::MinValue
    $hasDate = [System.DateTimeOffset]::TryParse($values.ExecutedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$executedAt)

    [pscustomobject]@{
        TenantId   = $tenantId.ToString()
        TenantName = if ([string]::IsNullOrWhiteSpace($values.TenantName)) { $tenantId.ToString() } else { $values.TenantName.Trim() }
        ExecutedAt = if ($hasDate) { $executedAt } else { $null }
    }
}
