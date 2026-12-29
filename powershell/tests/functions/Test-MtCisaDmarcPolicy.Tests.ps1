BeforeAll {
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Test-MtCisaDmarcRecordReject, Test-MtCisaDmarcAggregateCisa, Find-MtDmarcRecord, Resolve-MtDnsTxtRecord

    function New-TestLookup {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
        param(
            [string]$Name,
            [string[]]$Answers = @(),
            [string]$Status = 'Success',
            [string]$Message,
            [string]$DataSource = 'Traditional DNS',
            [string[]]$AttemptedDataSources = @()
        )

        return [pscustomobject]@{
            Name    = $Name
            Status  = $Status
            Answers = [string[]]$Answers
            Error   = $Message
            DataSource = $DataSource
            AttemptedDataSources = if ($AttemptedDataSources) {
                [string[]]$AttemptedDataSources
            }
            else {
                [string[]]@($DataSource)
            }
        }
    }

    function New-TestAcceptedDomain {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
        param(
            [string]$DomainName,
            [bool]$InitialDomain = $false,
            [bool]$IsCoexistenceDomain = $false
        )

        return [pscustomobject]@{
            DomainName          = $DomainName
            InitialDomain       = $InitialDomain
            IsCoexistenceDomain = $IsCoexistenceDomain
        }
    }
}

Describe 'CISA DMARC policy checks with DNS mocked' {
    BeforeEach {
        Clear-MtDnsCache
        $script:acceptedDomains = @()
        $script:dnsAnswers = @{}
        $script:dnsQueries = [System.Collections.Generic.List[string]]::new()
        $script:testResultMarkdown = $null
        $script:skippedBecause = $null

        Mock -ModuleName Maester Get-MtExo {
            return $script:acceptedDomains
        }
        Mock -ModuleName Maester Resolve-MtDnsTxtRecord {
            $script:dnsQueries.Add($Name)
            if ($script:dnsAnswers.ContainsKey($Name)) {
                $answer = $script:dnsAnswers[$Name]
                if ($answer -is [System.Management.Automation.PSCustomObject]) {
                    return $answer
                }
                return New-TestLookup -Name $Name -Answers $answer
            }
            return New-TestLookup -Name $Name -Status 'NXDomain'
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause)

            $script:testResultMarkdown = $Result
            $script:skippedBecause = $SkippedBecause
        }
    }

    Describe 'CISA.MS.EXO.4.2' {
        It 'checks every full accepted-domain name and excludes only the coexistence domain' {
            $script:acceptedDomains = @(
                (New-TestAcceptedDomain -DomainName 'contoso.onmicrosoft.com' -InitialDomain $true),
                (New-TestAcceptedDomain -DomainName 'contoso.mail.onmicrosoft.com' -IsCoexistenceDomain $true),
                (New-TestAcceptedDomain -DomainName 'example.co.uk'),
                (New-TestAcceptedDomain -DomainName 'fabrikam.com')
            )
            $script:dnsAnswers['_dmarc.contoso.onmicrosoft.com'] = 'v=DMARC1; p=reject;'
            $script:dnsAnswers['_dmarc.example.co.uk'] = 'v=DMARC1; p=reject;'
            $script:dnsAnswers['_dmarc.fabrikam.com'] = 'v=DMARC1; p=none;'

            Test-MtCisaDmarcRecordReject | Should -BeFalse

            $script:dnsQueries | Should -Contain '_dmarc.contoso.onmicrosoft.com'
            $script:dnsQueries | Should -Contain '_dmarc.example.co.uk'
            $script:dnsQueries | Should -Contain '_dmarc.fabrikam.com'
            $script:dnsQueries | Should -Not -Contain '_dmarc.co.uk'
            $script:dnsQueries | Should -Not -Contain '_dmarc.contoso.mail.onmicrosoft.com'
            $script:testResultMarkdown | Should -Match '\| example\.co\.uk \| ✅ Pass \|'
            $script:testResultMarkdown | Should -Match '\| fabrikam\.com \| ❌ Fail \|'
            $script:testResultMarkdown | Should -Not -Match 'contoso\.mail\.onmicrosoft\.com'
        }

        It 'uses an applicable parent record found by the DNS tree walk' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'mail.contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = 'v=DMARC1; p=reject;'

            Test-MtCisaDmarcRecordReject | Should -BeTrue

            $script:testResultMarkdown | Should -Match '\| mail\.contoso\.com \| ✅ Pass \| Traditional DNS \| \\_dmarc\.contoso\.com \| reject \|'
            $script:testResultMarkdown | Should -Match 'Data source'
        }

        It 'reports every failed lookup when a parent record applies' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'mail.sales.contoso.com')
            $script:dnsAnswers['_dmarc.mail.sales.contoso.com'] = New-TestLookup `
                -Name '_dmarc.mail.sales.contoso.com' `
                -Status 'Error' `
                -Message 'Author query timed out'
            $script:dnsAnswers['_dmarc.sales.contoso.com'] = New-TestLookup `
                -Name '_dmarc.sales.contoso.com' `
                -Status 'Error' `
                -Message 'Parent query failed'
            $script:dnsAnswers['_dmarc.contoso.com'] = 'v=DMARC1; p=reject;'

            Test-MtCisaDmarcRecordReject | Should -BeTrue

            $script:testResultMarkdown | Should -Match 'The DNS lookup for \\_dmarc\.mail\.sales\.contoso\.com failed\\: Author query timed out'
            $script:testResultMarkdown | Should -Match 'The DNS lookup for \\_dmarc\.sales\.contoso\.com failed\\: Parent query failed'
        }

        It 'identifies DNS over HTTPS as the evaluated source' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = New-TestLookup `
                -Name '_dmarc.contoso.com' `
                -Answers @('v=DMARC1; p=reject;') `
                -DataSource 'DNS over HTTPS' `
                -AttemptedDataSources 'Traditional DNS', 'DNS over HTTPS'

            Test-MtCisaDmarcRecordReject | Should -BeTrue

            $script:testResultMarkdown | Should -Match '\| contoso\.com \| ✅ Pass \| DNS over HTTPS \| \\_dmarc\.contoso\.com \|'
        }

        It 'does not treat sp=reject as p=reject' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = 'v=DMARC1; p=none; sp=reject;'

            Test-MtCisaDmarcRecordReject | Should -BeFalse

            $script:testResultMarkdown | Should -Match '\| contoso\.com \| ❌ Fail \| Traditional DNS \|[^|]*\| none \|'
        }

        It 'fails an ambiguous DMARC record when no parent record applies' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = @(
                'v=DMARC1; p=none;',
                'v=DMARC1; p=reject;'
            )

            Test-MtCisaDmarcRecordReject | Should -BeFalse

            $script:testResultMarkdown | Should -Match 'has more than one DMARC record'
        }

        It 'fails when the sole policy tag does not equal reject' -ForEach @(
            @{ Record = 'v=DMARC1; p=reject garbage;' }
            @{ Record = 'v=DMARC1; p=reject; p=;' }
        ) {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = $Record

            Test-MtCisaDmarcRecordReject | Should -BeFalse
        }

        It 'fails when no accepted domain is returned' {
            $script:acceptedDomains = @()

            Test-MtCisaDmarcRecordReject | Should -BeFalse

            $script:dnsQueries | Should -HaveCount 0
            $script:testResultMarkdown | Should -Match 'No accepted domains were returned'
        }

        It 'skips when DNS resolution is unavailable' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = New-TestLookup `
                -Name '_dmarc.contoso.com' `
                -Status 'NotAvailable' `
                -Message 'Missing dependency, Resolve-Dns not available'

            Test-MtCisaDmarcRecordReject | Should -BeNullOrEmpty

            $script:skippedBecause | Should -Be 'NotSupported'
        }

        It 'accepts and ignores the legacy Strict parameter' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = 'v=DMARC1; p=none;'

            Test-MtCisaDmarcRecordReject -Strict | Should -BeFalse
            $strictMarkdown = $script:testResultMarkdown
            Test-MtCisaDmarcRecordReject | Should -BeFalse

            $script:testResultMarkdown | Should -Be $strictMarkdown
        }
    }

    Describe 'CISA.MS.EXO.4.3' {
        It 'checks the current record and requires the CISA address in rua for every domain' {
            $script:acceptedDomains = @(
                (New-TestAcceptedDomain -DomainName 'agency.gov'),
                (New-TestAcceptedDomain -DomainName 'services.agency.gov')
            )
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:rua@agency.gov; ruf=mailto:forensic@agency.gov;'
            $script:dnsAnswers['_dmarc.services.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov; ruf=mailto:other-forensic@agency.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeTrue

            $script:testResultMarkdown | Should -Match '\| agency\.gov \| ✅ Pass \|'
            $script:testResultMarkdown | Should -Match '\| services\.agency\.gov \| ✅ Pass \|'
            $script:testResultMarkdown | Should -Match 'mailto\\:reports\\@dmarc\.cyber\.dhs\.gov'
            $script:testResultMarkdown | Should -Not -Match 'forensic'
        }

        It 'fails when any accepted domain lacks the CISA aggregate report target' {
            $script:acceptedDomains = @(
                (New-TestAcceptedDomain -DomainName 'agency.gov'),
                (New-TestAcceptedDomain -DomainName 'parked.example.com')
            )
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov;'
            $script:dnsAnswers['_dmarc.parked.example.com'] = 'v=DMARC1; p=reject; rua=mailto:dmarc@agency.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeFalse

            $script:testResultMarkdown | Should -Match '\| agency\.gov \| ✅ Pass \|'
            $script:testResultMarkdown | Should -Match '\| parked\.example\.com \| ❌ Fail \|'
        }

        It 'accepts a CISA target with a report-size suffix that has no unit' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.gov')
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov!100;'

            Test-MtCisaDmarcAggregateCisa | Should -BeTrue
        }

        It 'uses a parent record after the accepted domain lookup errors, as ScubaGear does' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'mail.agency.gov')
            $script:dnsAnswers['_dmarc.mail.agency.gov'] = New-TestLookup `
                -Name '_dmarc.mail.agency.gov' `
                -Status 'Error' `
                -Message 'Timed out'
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeTrue

            $script:testResultMarkdown | Should -Match '\| mail\.agency\.gov \| ✅ Pass \| Traditional DNS \| \\_dmarc\.agency\.gov \|'
            $script:testResultMarkdown | Should -Match 'The DNS lookup for \\_dmarc\.mail\.agency\.gov failed\\: Timed out'
        }

        It 'fails with AllDomains when no accepted domain is returned' {
            $script:acceptedDomains = @()

            Test-MtCisaDmarcAggregateCisa -AllDomains | Should -BeFalse

            $script:dnsQueries | Should -HaveCount 0
            $script:testResultMarkdown | Should -Match 'No accepted domains were returned'
        }

        It 'does not accept a CISA address found only in ruf' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.gov')
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:dmarc@agency.gov; ruf=mailto:reports@dmarc.cyber.dhs.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeFalse

            $script:testResultMarkdown | Should -Match 'rua tag does not include'
        }

        It 'skips non-.gov tenants unless AllDomains or the legacy Force parameter is set' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'contoso.com')
            $script:dnsAnswers['_dmarc.contoso.com'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeNullOrEmpty
            $script:skippedBecause | Should -Be 'NotDotGovDomain'
            $script:dnsQueries | Should -HaveCount 0

            Test-MtCisaDmarcAggregateCisa -AllDomains | Should -BeTrue
            Test-MtCisaDmarcAggregateCisa -Force | Should -BeTrue
        }

        It 'uses parent records and excludes the coexistence domain' {
            $script:acceptedDomains = @(
                (New-TestAcceptedDomain -DomainName 'agency.gov'),
                (New-TestAcceptedDomain -DomainName 'mail.agency.gov'),
                (New-TestAcceptedDomain -DomainName 'agency.mail.onmicrosoft.com' -IsCoexistenceDomain $true)
            )
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov;'

            Test-MtCisaDmarcAggregateCisa | Should -BeTrue

            $script:dnsQueries | Should -Not -Contain '_dmarc.agency.mail.onmicrosoft.com'
            $script:testResultMarkdown | Should -Match '\| mail\.agency\.gov \| ✅ Pass \| Traditional DNS \| \\_dmarc\.agency\.gov \|'
        }

        It 'fails a domain with more than one DMARC record and no parent record' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.gov')
            $script:dnsAnswers['_dmarc.agency.gov'] = @(
                'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov;',
                'v=DMARC1; p=none; rua=mailto:reports@dmarc.cyber.dhs.gov;'
            )

            Test-MtCisaDmarcAggregateCisa | Should -BeFalse

            $script:testResultMarkdown | Should -Match 'has more than one DMARC record'
        }

        It 'accepts and ignores the legacy Strict parameter' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.gov')
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:dmarc@agency.gov;'

            Test-MtCisaDmarcAggregateCisa -Strict | Should -BeFalse
            $strictMarkdown = $script:testResultMarkdown
            Test-MtCisaDmarcAggregateCisa | Should -BeFalse

            $script:testResultMarkdown | Should -Be $strictMarkdown
        }
    }

    Describe 'CISA.MS.EXO.4.4' {
        BeforeAll {
            Use-MtModuleFunction -Name Test-MtCisaDmarcReport
        }

        BeforeEach {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.gov')
            $script:validRecord = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:aggregate@provider.example; ruf=mailto:failure@provider.example;'
            Mock -ModuleName Maester Get-MailAuthenticationRecord { throw 'Unexpected legacy DNS lookup' }
        }

        It 'accepts an external reporting service and lists the two destinations separately' {
            $script:dnsAnswers['_dmarc.agency.gov'] = $script:validRecord

            Test-MtCisaDmarcReport | Should -BeTrue

            $script:testResultMarkdown | Should -Match '^Well done\.'
            $script:testResultMarkdown | Should -Match 'aggregate\\@provider\.example[^|]*\|[^|]*failure\\@provider\.example'
        }

        It 'accepts a monitoring policy, whitespace, case variations, and report size limits' {
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=none; RUA = mailto:ops@agency.gov!5m, MAILTO:reports@dmarc.cyber.dhs.gov!100; RUF=mailto:ops@agency.gov!2k'
            Test-MtCisaDmarcReport | Should -BeTrue
        }

        It 'accepts <Case> without requiring the CISA mailbox' -ForEach @(
            @{ Case = 'two agency addresses'; Rua = 'mailto:a@agency.gov,mailto:b@agency.gov' }
            @{ Case = 'one agency address'; Rua = 'mailto:a@agency.gov' }
        ) {
            $script:dnsAnswers['_dmarc.agency.gov'] = "v=DMARC1; p=reject; rua=$Rua; ruf=mailto:ops@agency.gov"
            Test-MtCisaDmarcReport | Should -BeTrue
            $script:testResultMarkdown | Should -Match '^Well done\.'
            $script:testResultMarkdown | Should -Not -Match 'CISA|dmarc\.cyber\.dhs\.gov'
        }

        It 'fails with <Case>' -ForEach @(
            @{ Case = 'no agency aggregate address'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov; ruf=mailto:ops@agency.gov' }
            @{ Case = 'two copies of the CISA address'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:REPORTS@dmarc.cyber.dhs.gov!12m; ruf=mailto:ops@agency.gov' }
            @{ Case = 'no failure address'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:a@agency.gov' }
            @{ Case = 'a different tag containing ruf'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:a@agency.gov; x-ruf=mailto:b@agency.gov' }
            @{ Case = 'a malformed mail address'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:a@agency.gov; ruf=mailto:@agency.gov' }
            @{ Case = 'an unrelated URI'; Tags = 'rua=mailto:reports@dmarc.cyber.dhs.gov,https://a@agency.gov; ruf=mailto:b@agency.gov' }
        ) {
            $script:dnsAnswers['_dmarc.agency.gov'] = "v=DMARC1; p=reject; $Tags"
            Test-MtCisaDmarcReport | Should -BeFalse
            $script:testResultMarkdown | Should -Match 'agency\.gov \| ❌ Fail'
        }

        It 'does not combine tags from different accepted domains' {
            $script:acceptedDomains += New-TestAcceptedDomain -DomainName 'parked.example'
            $script:dnsAnswers['_dmarc.agency.gov'] = 'v=DMARC1; p=reject; rua=mailto:reports@dmarc.cyber.dhs.gov,mailto:ops@agency.gov'
            $script:dnsAnswers['_dmarc.parked.example'] = 'v=DMARC1; p=reject; ruf=mailto:ops@agency.gov'

            Test-MtCisaDmarcReport | Should -BeFalse
            $script:testResultMarkdown | Should -Match 'agency\.gov \| ❌ Fail'
            $script:testResultMarkdown | Should -Match 'parked\.example \| ❌ Fail'
        }

        It 'uses the parent record once, reports a failed lookup and omits the coexistence domain' {
            $script:acceptedDomains += New-TestAcceptedDomain -DomainName 'mail.agency.gov'
            $script:acceptedDomains += New-TestAcceptedDomain -DomainName 'agency.mail.onmicrosoft.com' -IsCoexistenceDomain $true
            $script:dnsAnswers['_dmarc.mail.agency.gov'] = New-TestLookup -Name '_dmarc.mail.agency.gov' -Status Error -Message 'Timed out'
            $script:dnsAnswers['_dmarc.agency.gov'] = $script:validRecord

            Test-MtCisaDmarcReport | Should -BeTrue
            @($script:dnsQueries | Where-Object { $_ -eq '_dmarc.agency.gov' }) | Should -HaveCount 1
            $script:dnsQueries | Should -Not -Contain '_dmarc.agency.mail.onmicrosoft.com'
            $script:testResultMarkdown | Should -Match 'mail\.agency\.gov \| ✅ Pass \| Traditional DNS \| \\_dmarc\.agency\.gov'
            $script:testResultMarkdown | Should -Match 'Timed out'
        }

        It 'checks non-government domains only when requested if no .gov domain exists' {
            $script:acceptedDomains = @(New-TestAcceptedDomain -DomainName 'agency.example')
            $script:dnsAnswers['_dmarc.agency.example'] = $script:validRecord
            Test-MtCisaDmarcReport | Should -BeNullOrEmpty
            $script:skippedBecause | Should -Be 'NotDotGovDomain'
            $script:dnsQueries | Should -HaveCount 0
            Test-MtCisaDmarcReport -AllDomains | Should -BeTrue
        }

        It 'fails when no applicable DMARC record exists' {
            Test-MtCisaDmarcReport | Should -BeFalse
            $script:testResultMarkdown | Should -Match 'No applicable DMARC record'
        }

        It 'fails with multiple records and no parent record' {
            $script:dnsAnswers['_dmarc.agency.gov'] = @($script:validRecord, $script:validRecord)
            Test-MtCisaDmarcReport | Should -BeFalse
            $script:testResultMarkdown | Should -Match 'more than one DMARC record'
        }

        It 'skips when no resolver is available' {
            $script:dnsAnswers['_dmarc.agency.gov'] = New-TestLookup -Name '_dmarc.agency.gov' -Status NotAvailable
            Test-MtCisaDmarcReport | Should -BeNullOrEmpty
            $script:skippedBecause | Should -Be 'NotSupported'
        }

        It 'reports an error when the DNS lookup fails and no parent record is available' {
            $script:dnsAnswers['_dmarc.agency.gov'] = New-TestLookup -Name '_dmarc.agency.gov' -Status Error -Message 'Timed out'
            { Test-MtCisaDmarcReport } | Should -Throw '*Timed out*'
        }

        It 'skips an Exchange read denied with HTTP <_>' -ForEach @(401, 403) {
            $script:httpStatus = $_
            Mock -ModuleName Maester Get-MtExo {
                throw [Net.Http.HttpRequestException]::new('Denied', $null, [Net.HttpStatusCode]$script:httpStatus)
            }
            Test-MtCisaDmarcReport | Should -BeNullOrEmpty
            $script:skippedBecause | Should -Be 'NotAuthorized'
            $script:dnsQueries | Should -HaveCount 0
        }

        It 'preserves a service error from Exchange' {
            Mock -ModuleName Maester Get-MtExo { throw [Net.Http.HttpRequestException]::new('Unavailable', $null, [Net.HttpStatusCode]503) }
            { Test-MtCisaDmarcReport } | Should -Throw '*Unavailable*'
        }
    }
}
