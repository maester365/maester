function Invoke-MtSocAttestationDomainCheck {
    <#
    .SYNOPSIS
    Evaluates attested SOC-CMM controls for a given domain and formats the Maester test result detail.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Business', 'People', 'Process')]
        [string] $Domain
    )

    $att = Get-MtSocCmmAttestation -Domain $Domain

    if (-not $att.Configured) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "SocCmm.AttestationPath is not configured. Copy packs/soc-cmm/examples/soc-cmm-attestations.sample.json and set SocCmm.AttestationPath in maester-config.json to evaluate SOC-CMM $Domain controls."
        return $null
    }

    if (-not $att.Found) {
        Add-MtTestResultDetail -Result "The configured SOC-CMM attestation file at ``$(Get-MtSocSafeMarkdown $att.Path)`` was not found."
        return $false
    }

    if ($att.Controls.Count -eq 0) {
        Add-MtTestResultDetail -Result "No SOC-CMM **$Domain** domain controls were found in ``$(Get-MtSocSafeMarkdown $att.Path)``."
        return $false
    }

    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Control | Aspect | Score | Last Reviewed | Evidence | Status |')
    $md.Add('| --- | --- | ---: | --- | --- | --- |')

    foreach ($c in $att.Controls) {
        $statusParts = @()
        if ($c.IsStale) { $statusParts += "Stale (>$($att.MaxAgeDays)d)" }
        if (-not $c.HasEvidence) { $statusParts += 'Missing evidence' }
        if (-not $c.MeetsTarget) { $statusParts += "Below Level $($att.TargetLevel)" }
        $statusText = if ($statusParts.Count -eq 0) { '✅ Current' } else { '❌ ' + ($statusParts -join '; ') }
        $evText = if ($c.HasEvidence) { "[Link]($($c.EvidenceUrl))" } else { 'Missing' }
        $md.Add("| ``$(Get-MtSocSafeMarkdown $c.Id)`` | $(Get-MtSocSafeMarkdown $c.Aspect) | $($c.Score) / 5.0 | $($c.LastReviewed) | $evText | $statusText |")
    }

    $passed = ($att.StaleCount -eq 0) -and ($att.MissingEvid -eq 0) -and ($att.BelowTarget -eq 0)
    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. All $($att.Controls.Count) SOC-CMM **$Domain** controls are current, evidenced, and meet target maturity Level **$($att.TargetLevel)** (average: **$($att.Average) / 5.0**).`n`n" + ($md -join "`n"))
    } else {
        Add-MtTestResultDetail -Result ("SOC-CMM **$Domain** attestation review found gaps: $($att.StaleCount) stale, $($att.MissingEvid) missing evidence, $($att.BelowTarget) below target Level $($att.TargetLevel) (average: **$($att.Average) / 5.0**).`n`n" + ($md -join "`n"))
    }

    return $passed
}
