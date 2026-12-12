function Get-MtSocCmmAttestation {
    <#
    .SYNOPSIS
    Reads and validates SOC-CMM self-assessment attestations for one or all domains from SocCmm.AttestationPath.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()]
        [ValidateSet('All', 'Business', 'People', 'Process', 'Technology', 'Services')]
        [string] $Domain = 'All'
    )

    $path = [string](Get-MtSetting -Name 'SocCmm.AttestationPath' -Default '')
    $maxAgeDays = [int](Get-MtSetting -Name 'SocCmm.AttestationMaxAgeDays' -Default 90)
    $targetLevel = [int](Get-MtSetting -Name 'SocCmm.TargetMaturityLevel' -Default 3)

    if ([string]::IsNullOrWhiteSpace($path)) {
        return [pscustomobject]@{
            Configured  = $false
            Path        = ''
            Found       = $false
            Controls    = @()
            StaleCount  = 0
            BelowTarget = 0
            MissingEvid = 0
            Average     = $null
            MaxAgeDays  = $maxAgeDays
            TargetLevel = $targetLevel
        }
    }

    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return [pscustomobject]@{
            Configured  = $true
            Path        = $path
            Found       = $false
            Controls    = @()
            StaleCount  = 0
            BelowTarget = 0
            MissingEvid = 0
            Average     = $null
            MaxAgeDays  = $maxAgeDays
            TargetLevel = $targetLevel
        }
    }

    $doc = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json -Depth 10
    $rawControls = @($(if ($doc.PSObject.Properties['controls']) { $doc.controls }))
    if ($Domain -ne 'All') {
        $rawControls = @($rawControls | Where-Object { $_.domain -eq $Domain })
    }

    $cutoff = [datetime]::UtcNow.AddDays(-$maxAgeDays)
    $evaluated = [System.Collections.Generic.List[pscustomobject]]::new()
    $staleCount = 0
    $belowTarget = 0
    $missingEvid = 0
    $scoreSum = 0.0

    foreach ($c in $rawControls) {
        $score = [math]::Min(5.0, [math]::Max(0.0, [double]$c.score))
        $scoreSum += $score

        $reviewedDate = [datetime]::MinValue
        $dateValid = [datetime]::TryParse(
            [string]$c.lastReviewed,
            [cultureinfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal,
            [ref]$reviewedDate
        )
        $isStale = (-not $dateValid) -or ($reviewedDate -lt $cutoff)
        $hasEvidence = -not [string]::IsNullOrWhiteSpace([string]$c.evidenceUrl)
        $meetsTarget = $score -ge $targetLevel

        if ($isStale) { $staleCount++ }
        if (-not $hasEvidence) { $missingEvid++ }
        if (-not $meetsTarget) { $belowTarget++ }

        $evaluated.Add([pscustomobject]@{
                Id           = [string]$c.id
                Domain       = [string]$c.domain
                Aspect       = [string]$c.aspect
                Title        = [string]$c.title
                Score        = [math]::Round($score, 1)
                Owner        = [string]$c.owner
                LastReviewed = if ($dateValid) { $reviewedDate.ToString('yyyy-MM-dd') } else { 'Invalid' }
                EvidenceUrl  = [string]$c.evidenceUrl
                IsStale      = $isStale
                HasEvidence  = $hasEvidence
                MeetsTarget  = $meetsTarget
            })
    }

    $avg = if ($evaluated.Count -gt 0) { [math]::Round($scoreSum / $evaluated.Count, 2) } else { $null }

    return [pscustomobject]@{
        Configured  = $true
        Path        = $path
        Found       = $true
        Controls    = $evaluated.ToArray()
        StaleCount  = $staleCount
        BelowTarget = $belowTarget
        MissingEvid = $missingEvid
        Average     = $avg
        MaxAgeDays  = $maxAgeDays
        TargetLevel = $targetLevel
    }
}
