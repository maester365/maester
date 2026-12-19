function Test-MtCisaDmarcAggregateCisa {
    <#
    .SYNOPSIS
    Checks state of DMARC records for all exo domains

    .DESCRIPTION
    Every applicable accepted domain must have a DMARC aggregate report target of
    mailto:reports@dmarc.cyber.dhs.gov. The record can be published at the accepted domain or an applicable
    parent domain.

    .EXAMPLE
    Test-MtCisaDmarcAggregateCisa

    Returns true when every applicable accepted domain reports aggregate DMARC data to CISA. If there is no
    accepted .gov domain, the test skips.

    .EXAMPLE
    Test-MtCisaDmarcAggregateCisa -Force

    Runs the check even when there is no accepted .gov domain.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaDmarcAggregateCisa
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Strict', Justification = 'Kept so that configurations that set it still run')]
    [MaesterTest(
        Id = 'CISA.MS.EXO.4.3',
        Title = 'The DMARC point of contact for aggregate reports SHALL include reports@dmarc.cyber.dhs.gov.',
        Product = 'exchange',
        Feature = 'email-authentication',
        Area = 'email-protection',
        ResourceType = 'Domain',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1684.002',
        Control = 'cisa-scuba:MS.EXO.4.3',
        Service = 'ExchangeOnline',
        Author = 'soulemike',
        Contributor = 'raidoo9'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Run the check even when no accepted .gov domain exists. Force is retained as a command alias.
        [Alias('Force')]
        [switch]$AllDomains,

        # No longer used: every accepted domain is checked. Kept so that configurations that set it still run.
        [switch]$Strict
    )

    $acceptedDomains = @(Get-MtExo -Request AcceptedDomain | Sort-Object -Property DomainName -Unique)
    $govDomains = @($acceptedDomains | Where-Object { $_.DomainName -match '(?i)\.gov$' })
    if ($govDomains.Count -eq 0 -and -not $AllDomains) {
        Add-MtTestResultDetail -SkippedBecause NotDotGovDomain
        return $null
    }

    # ScubaGear excludes only the coexistence domain. Once this check applies, all other accepted domains are
    # evaluated, including initial and parked domains.
    $domains = @($acceptedDomains | Where-Object { -not $_.IsCoexistenceDomain })
    if ($domains.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No accepted domains were returned, so the DMARC aggregate report targets could not be evaluated.'
        return $false
    }

    $dnsCache = @{}
    $report = [System.Collections.Generic.List[object]]::new()
    foreach ($domain in $domains) {
        $dmarcRecord = Find-MtDmarcRecord -DomainName $domain.DomainName -Cache $dnsCache
        $notAvailable = @($dmarcRecord.Lookups | Where-Object { $_.Status -eq 'NotAvailable' })
        if ($notAvailable) {
            Write-Verbose $notAvailable[0].Error
            Add-MtTestResultDetail -SkippedBecause NotSupported
            return $null
        }

        $passed = $false
        $aggregateTargets = [System.Collections.Generic.List[string]]::new()
        $details = $null
        $failedLookupDetails = @(
            $dmarcRecord.Lookups |
                Where-Object { $_.Status -eq 'Error' } |
                ForEach-Object { "The DNS lookup for $($_.Name) failed: $($_.Error)" }
        )
        if ($null -eq $dmarcRecord.Record) {
            $ambiguousLookup = $dmarcRecord.Lookups |
                Where-Object { @($_.Answers -match '^v=DMARC1').Count -gt 1 } |
                Select-Object -First 1
            $details = 'No applicable DMARC record found.'
            if ($ambiguousLookup) {
                $details += " $($ambiguousLookup.Name) has more than one DMARC record."
            }
        } elseif (-not $dmarcRecord.Record.StartsWith('v=DMARC1;', [System.StringComparison]::Ordinal)) {
            $details = "The record does not start with v=DMARC1;: $($dmarcRecord.Record)"
        } else {
            $ruaMatches = @([regex]::Matches(
                    $dmarcRecord.Record,
                    '(?i)(?:^|;)\s*rua\s*=\s*([^;]*)'
                ))
            foreach ($ruaMatch in $ruaMatches) {
                foreach ($target in ($ruaMatch.Groups[1].Value -split ',')) {
                    $trimmedTarget = $target.Trim()
                    if ($trimmedTarget -and -not $aggregateTargets.Contains($trimmedTarget)) {
                        $aggregateTargets.Add($trimmedTarget)
                    }
                }
            }

            $hasCisaTarget = @($aggregateTargets | Where-Object {
                    $_ -match '(?i)^mailto:reports@dmarc\.cyber\.dhs\.gov(?:!\d+(?:[kmgt])?)?$'
                }).Count -gt 0
            if ($hasCisaTarget) {
                $passed = $true
                $details = 'The applicable record includes the CISA aggregate report target.'
            } else {
                $details = 'The rua tag does not include mailto:reports@dmarc.cyber.dhs.gov.'
            }
        }
        if ($failedLookupDetails.Count -gt 0) {
            $details += ' ' + ($failedLookupDetails -join ' ')
        }

        $report.Add([pscustomobject]@{
                DomainName      = $dmarcRecord.DomainName
                PolicyDomain    = $dmarcRecord.PolicyDomain
                DataSource      = if ($dmarcRecord.DataSource) {
                    $dmarcRecord.DataSource
                }
                else {
                    @($dmarcRecord.AttemptedDataSources) -join ', '
                }
                AggregateTarget = [string[]]$aggregateTargets
                Passed          = $passed
                Details         = $details
            })
    }

    $testResult = @($report | Where-Object { -not $_.Passed }).Count -eq 0
    if ($testResult) {
        $testResultMarkdown = "Well done. Every applicable accepted domain sends aggregate DMARC reports to CISA.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "One or more accepted domains do not send aggregate DMARC reports to CISA.`n`n%TestResult%"
    }

    $result = "| Domain | Result | Data source | Found at | Aggregate targets | Details |`n"
    $result += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($item in $report) {
        $itemResult = if ($item.Passed) { '✅ Pass' } else { '❌ Fail' }
        $foundAt = if ($item.PolicyDomain) {
            Get-MtSafeMarkdown "_dmarc.$($item.PolicyDomain)"
        } else {
            '-'
        }
        $targets = @($item.AggregateTarget | ForEach-Object { Get-MtSafeMarkdown $_ }) -join '<br />'
        if (-not $targets) {
            $targets = '-'
        }
        $dataSource = if ($item.DataSource) { Get-MtSafeMarkdown $item.DataSource } else { '-' }
        $result += "| $(Get-MtSafeMarkdown $item.DomainName) | $itemResult | $dataSource | $foundAt | $targets | $(Get-MtSafeMarkdown $item.Details) |`n"
    }

    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $result)

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
