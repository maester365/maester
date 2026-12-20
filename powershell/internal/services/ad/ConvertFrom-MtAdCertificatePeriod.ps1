function ConvertFrom-MtAdCertificatePeriod {
    [CmdletBinding()]
    [OutputType([double])]
    param(
        [Parameter(Mandatory)] [object] $Value
    )

    $ticks = if ($Value -is [timespan]) { -[Math]::Abs($Value.Ticks) } else {
        $bytes = [byte[]]$Value
        if ($bytes.Length -ne 8) { throw 'An AD certificate validity interval must contain eight bytes.' }
        [BitConverter]::ToInt64($bytes, 0)
    }
    if ($ticks -ge 0 -or $ticks -eq [long]::MinValue) { throw 'The AD certificate validity interval is invalid.' }
    return [timespan]::FromTicks(-$ticks).TotalDays
}
