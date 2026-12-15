function Test-MtCisaDmarcRecordReject {
    <#
    .SYNOPSIS
    Checks state of DMARC records for all exo domains

    .DESCRIPTION
    Every accepted domain except the coexistence domain must resolve to a DMARC record whose policy tag is
    p=reject. The record can be published at the accepted domain or at an applicable parent domain.

    .EXAMPLE
    Test-MtCisaDmarcRecordReject

    Returns true when every applicable accepted domain has a DMARC policy of reject.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaDmarcRecordReject
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Strict', Justification = 'Kept so that configurations that set it still run')]
    [MaesterTest(
        Id = 'CISA.MS.EXO.4.2',
        Title = 'The DMARC message rejection option SHALL be p=reject.',
        Product = 'exchange',
        Feature = 'email-authentication',
        Area = 'email-protection',
        ResourceType = 'Domain',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'High',
        Mitre = ('T1566', 'T1598', 'T1684.002'),
        Control = 'cisa-scuba:MS.EXO.4.2',
        Service = 'ExchangeOnline',
        Author = 'soulemike',
        Contributor = ('JeanPhilippeGeorge', 'raidoo9')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # No longer used: every accepted domain is checked. Kept so that configurations that set it still run.
        [switch]$Strict
    )

    # The coexistence domain is managed by Microsoft. Every other accepted domain, including the initial domain,
    # is evaluated by its full name.
    $domains = @(Get-MtExo -Request AcceptedDomain |
            Where-Object { -not $_.IsCoexistenceDomain } |
            Sort-Object -Property DomainName -Unique)
    if ($domains.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No accepted domains were returned, so the DMARC policies could not be evaluated.'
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
        $policy = $null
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
            $policyValues = @(
                foreach ($tag in ($dmarcRecord.Record -split ';')) {
                    if ($tag -match '^\s*p\s*=\s*(.*)\s*$') {
                        $Matches[1].Trim().ToLowerInvariant()
                    }
                }
            )
            if ($policyValues.Count -eq 1) {
                $policy = $policyValues[0]
            }

            if ($policyValues.Count -gt 1) {
                $details = "The record contains more than one p tag: $($dmarcRecord.Record)"
            } elseif ($policy -eq 'reject') {
                $passed = $true
                $details = "The applicable record uses p=reject: $($dmarcRecord.Record)"
            } elseif ([string]::IsNullOrEmpty($policy)) {
                $details = "The record has no p tag: $($dmarcRecord.Record)"
            } else {
                $details = "The record uses p=$policy instead of p=reject: $($dmarcRecord.Record)"
            }
        }
        if ($failedLookupDetails.Count -gt 0) {
            $details += ' ' + ($failedLookupDetails -join ' ')
        }

        $report.Add([pscustomobject]@{
                DomainName   = $dmarcRecord.DomainName
                PolicyDomain = $dmarcRecord.PolicyDomain
                DataSource   = if ($dmarcRecord.DataSource) {
                    $dmarcRecord.DataSource
                }
                else {
                    @($dmarcRecord.AttemptedDataSources) -join ', '
                }
                Policy       = $policy
                Passed       = $passed
                Details      = $details
            })
    }

    $testResult = @($report | Where-Object { -not $_.Passed }).Count -eq 0
    if ($testResult) {
        $testResultMarkdown = "Well done. Every applicable accepted domain has a DMARC policy of p=reject.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "One or more accepted domains do not have a DMARC policy of p=reject.`n`n%TestResult%"
    }

    $result = "| Domain | Result | Data source | Found at | Policy | Details |`n"
    $result += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($item in $report) {
        $itemResult = if ($item.Passed) { '✅ Pass' } else { '❌ Fail' }
        $foundAt = if ($item.PolicyDomain) {
            Get-MtSafeMarkdown "_dmarc.$($item.PolicyDomain)"
        } else {
            '-'
        }
        $policyText = if ($item.Policy) { Get-MtSafeMarkdown $item.Policy } else { '-' }
        $dataSource = if ($item.DataSource) { Get-MtSafeMarkdown $item.DataSource } else { '-' }
        $result += "| $(Get-MtSafeMarkdown $item.DomainName) | $itemResult | $dataSource | $foundAt | $policyText | $(Get-MtSafeMarkdown $item.Details) |`n"
    }

    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $result)

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
