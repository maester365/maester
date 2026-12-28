function Test-MtCisaDmarcReport {
    <#
    .SYNOPSIS
    Checks the DMARC aggregate and failure report contacts for accepted domains.

    .DESCRIPTION
    The applicable DMARC record must list CISA and a separate contact in rua, plus a contact in ruf.
    The contact can be an external reporting service. Only the coexistence domain is excluded.

    .PARAMETER AllDomains
    Check accepted domains even when none ends in .gov.

    .EXAMPLE
    Test-MtCisaDmarcReport

    Checks every applicable accepted domain when at least one .gov domain is present.

    .LINK
    https://maester.dev/docs/tests/CISA.MS.EXO.4.4
    #>
    [MaesterTest(
        Id = 'CISA.MS.EXO.4.4',
        Title = 'An agency point of contact SHOULD be included for aggregate and failure reports.',
        Product = 'exchange',
        Feature = 'email-authentication',
        Area = 'email-protection',
        ResourceType = 'Domain',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1684.002',
        Control = 'cisa-scuba:MS.EXO.4.4',
        Service = 'ExchangeOnline',
        Author = 'soulemike',
        Contributor = ('merill', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [switch]$AllDomains
    )

    try {
        $acceptedDomains = @(Get-MtExo -Request AcceptedDomain | Sort-Object -Property DomainName -Unique)
    } catch {
        if ($_.Exception.Response.StatusCode -in 401, 403 -or $_.Exception.StatusCode -in 401, 403) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result 'Exchange Online denied access to accepted domains.'
            return $null
        }
        throw
    }

    if (-not $AllDomains -and -not ($acceptedDomains | Where-Object { $_.DomainName -match '\.gov$' })) {
        Add-MtTestResultDetail -SkippedBecause NotDotGovDomain
        return $null
    }

    $domains = @($acceptedDomains | Where-Object { -not $_.IsCoexistenceDomain })
    if ($domains.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No accepted domains were returned for the DMARC contact check.'
        return $false
    }

    $dnsCache = @{}
    $cisa = 'reports@dmarc.cyber.dhs.gov'
    $result = "| Domain | Result | Data source | Found at | Aggregate contacts (rua) | Failure contacts (ruf) | Details |`n"
    $result += "| --- | --- | --- | --- | --- | --- | --- |`n"
    $failed = $false
    $errors = [System.Collections.Generic.List[string]]::new()
    $unavailable = $false

    foreach ($domain in $domains) {
        $record = Find-MtDmarcRecord -DomainName $domain.DomainName -Cache $dnsCache
        $lookupErrors = @($record.Lookups | Where-Object Status -EQ 'Error' | ForEach-Object { "DNS lookup for $($_.Name) failed: $($_.Error)" })
        $contacts = @{ rua = @(); ruf = @() }
        $details = [System.Collections.Generic.List[string]]::new()
        $status = $null

        if ($record.Lookups.Status -contains 'NotAvailable') {
            $unavailable = $true
            $status = 'Skipped'
            $details.Add('No DNS resolver is available.')
        } elseif (-not $record.Record -and $lookupErrors.Count) {
            $errors.Add($lookupErrors -join ' ')
            $status = 'Error'
        } elseif (-not $record.Record) {
            $details.Add('No applicable DMARC record found.')
            if ($record.Lookups | Where-Object { @($_.Answers -match '^v=DMARC1').Count -gt 1 }) {
                $details.Add('A lookup returned more than one DMARC record.')
            }
        } elseif (-not $record.Record.StartsWith('v=DMARC1;', [StringComparison]::Ordinal)) {
            $details.Add('The record does not start with v=DMARC1;.')
        } else {
            foreach ($tag in $record.Record -split ';') {
                if ($tag -notmatch '^\s*(rua|ruf)\s*=\s*(.*)$') { continue }
                $name = $Matches[1]
                foreach ($target in $Matches[2] -split ',') {
                    if ($target.Trim() -match '^mailto:([^@\s]+@[^@\s!]+)(?:!\d+[kmgt]?)?$') {
                        $address = $Matches[1]
                        $mailbox = $null
                        if ([Net.Mail.MailAddress]::TryCreate($address, [ref]$mailbox) -and $mailbox.Address -eq $address -and $address -notin $contacts[$name]) {
                            $contacts[$name] += $address
                        }
                    }
                }
            }

            if ($cisa -notin $contacts.rua) { $details.Add("Missing $cisa in rua.") }
            if (-not ($contacts.rua | Where-Object { $_ -ne $cisa })) { $details.Add('Missing agency contact in rua.') }
            if (-not $contacts.ruf) { $details.Add('Missing failure report contact in ruf.') }
            if ($details.Count -eq 0) { $status = '✅ Pass' }
        }

        if (-not $status) {
            $failed = $true
            $status = '❌ Fail'
        }
        $foundAt = if ($record.PolicyDomain) { Get-MtSafeMarkdown "_dmarc.$($record.PolicyDomain)" } else { '-' }
        $source = if ($record.DataSource) { $record.DataSource } else { $record.AttemptedDataSources -join ', ' }
        $rua = @($contacts.rua | ForEach-Object { Get-MtSafeMarkdown $_ }) -join '<br />'
        $ruf = @($contacts.ruf | ForEach-Object { Get-MtSafeMarkdown $_ }) -join '<br />'
        $note = (@($details) + $lookupErrors) -join ' '
        $result += "| $(Get-MtSafeMarkdown $domain.DomainName) | $status | $(Get-MtSafeMarkdown $source) | $foundAt | $rua | $ruf | $(Get-MtSafeMarkdown $note) |`n"
    }

    if ($failed) {
        Add-MtTestResultDetail -Result "Review the missing DMARC report contacts for the domains below.`n`n$result"
        return $false
    }
    if ($errors.Count) { throw ($errors -join ' ') }
    if ($unavailable) {
        Add-MtTestResultDetail -SkippedBecause NotSupported -Result $result
        return $null
    }
    Add-MtTestResultDetail -Result "Well done. Each applicable domain lists CISA and another contact for aggregate DMARC reports, plus a contact for failure reports.`n`n$result"
    return $true
}
