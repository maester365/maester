function Add-MtPkiResultDetail {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Rows,
        [Parameter(Mandatory)] [string] $Summary
    )

    if ($Rows.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -SkippedCustomReason 'No applicable PKI objects were returned by the completed inventory.'
    }
    $reviewTargets = @($Rows | Where-Object { $_.PSObject.Properties['Status'] -and $_.Status -eq 'Investigate' })
    $failed = @($Rows | Where-Object { -not $_.Compliant -and $_ -notin $reviewTargets })
    $message = if ($failed.Count -gt 0) { "Review and remediate $($failed.Count) PKI finding(s). $Summary" } elseif ($reviewTargets.Count -gt 0) { "Investigate the listed PKI targets. $Summary" } else { "Well done. $Summary" }
    if ($reviewTargets.Count -gt 0) { $message += " Review $($reviewTargets.Count) advisory or unmeasured target(s); see each observation for the reason." }
    $table = "| Object | Identifier | Observed | Expected | Result |`n| --- | --- | --- | --- | --- |`n"
    foreach ($row in $Rows) {
        $cells = foreach ($key in 'Name', 'Id', 'Observed', 'Expected') {
            Get-MtSafeMarkdown -Text ([string]$row.$key)
        }
        $status = if ($row -in $reviewTargets) { 'Investigate' } elseif ($row.Compliant) { 'Passed' } else { 'Failed' }
        $table += "| $($cells[0]) | $($cells[1]) | $($cells[2]) | $($cells[3]) | $status |`n"
    }
    if ($reviewTargets.Count -gt 0 -and $failed.Count -eq 0) {
        Add-MtTestResultDetail -Investigate -Result "$message`n`n$table"
    } else {
        Add-MtTestResultDetail -Result "$message`n`n$table"
    }
    return ($failed.Count -eq 0 -and $reviewTargets.Count -eq 0)
}
