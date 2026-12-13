Describe 'Resolve-MtDnsName' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Resolve-MtDnsName

        # Neither resolver has to be installed: stub whichever is missing so Pester can mock it offline.
        $script:CreatedStubs = & (Get-Module Maester) {
            $created = @()
            if (-not (Get-Command 'Resolve-Dns' -ErrorAction SilentlyContinue)) {
                Set-Item -Path 'Function:script:Resolve-Dns' -Value {
                    [CmdletBinding()]
                    param($Query, $QueryType, $NameServer)
                    throw 'Resolve-Dns must be mocked in this test.'
                }
                $created += 'Resolve-Dns'
            }
            if (-not (Get-Command 'Resolve-DnsName' -ErrorAction SilentlyContinue)) {
                Set-Item -Path 'Function:script:Resolve-DnsName' -Value {
                    [CmdletBinding()]
                    param($Name, $Type, $Server)
                    throw 'Resolve-DnsName must be mocked in this test.'
                }
                $created += 'Resolve-DnsName'
            }
            $created
        }

        function New-DnsResponse {
            param([object[]] $Answers = @(), [switch] $HasError, [string] $ErrorMessage)
            [pscustomobject]@{ Answers = $Answers; HasError = [bool]$HasError; ErrorMessage = $ErrorMessage }
        }
    }

    AfterAll {
        & (Get-Module Maester) {
            param($Names)
            foreach ($name in $Names) { Remove-Item -Path "Function:script:$name" -ErrorAction SilentlyContinue }
        } $script:CreatedStubs
    }

    Context 'on macOS and Linux' -Skip:$IsWindows {

        It 'returns MX answers with the Resolve-DnsName properties and drops other record types' {
            Mock -ModuleName Maester Resolve-Dns {
                New-DnsResponse -Answers @(
                    [pscustomobject]@{ RecordType = 'MX'; DomainName = 'contoso.example.'; Exchange = 'contoso-example.mail.protection.outlook.com.'; Preference = 10; TimeToLive = 3600 }
                    [pscustomobject]@{ RecordType = 'CNAME'; DomainName = 'contoso.example.'; CanonicalName = 'other.example.'; TimeToLive = 3600 }
                )
            }

            $records = @(Resolve-MtDnsName -Name 'contoso.example' -Type MX)

            $records.Count | Should -Be 1
            $records[0].Type | Should -Be 'MX'
            $records[0].Name | Should -Be 'contoso.example'
            $records[0].NameExchange | Should -Be 'contoso-example.mail.protection.outlook.com'
            $records[0].Preference | Should -Be 10
            $records[0].Section | Should -Be 'Answer'
            Should -Invoke Resolve-Dns -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Query -eq 'contoso.example' -and $QueryType -eq 'MX' -and $null -eq $NameServer
            }
        }

        It 'returns each TXT record with its character strings in Strings' {
            Mock -ModuleName Maester Resolve-Dns {
                New-DnsResponse -Answers @(
                    [pscustomobject]@{ RecordType = 'TXT'; DomainName = 'contoso.example.'; Text = @('v=spf1 include:spf.protection.outlook.com', ' -all'); TimeToLive = 300 }
                    [pscustomobject]@{ RecordType = 'TXT'; DomainName = 'contoso.example.'; Text = @('verification=abc'); TimeToLive = 300 }
                )
            }

            $spf = Resolve-MtDnsName -Name 'contoso.example' -Type TXT |
                Where-Object { $_.strings -match 'v=spf1' } | Select-Object -ExpandProperty strings

            $spf | Should -Be @('v=spf1 include:spf.protection.outlook.com', ' -all')
        }

        It 'returns a CNAME target in NameHost without the trailing dot' {
            Mock -ModuleName Maester Resolve-Dns {
                New-DnsResponse -Answers @(
                    [pscustomobject]@{ RecordType = 'CNAME'; DomainName = 'selector1._domainkey.contoso.example.'; CanonicalName = 'selector1-contoso-example._domainkey.contoso.onmicrosoft.com.'; TimeToLive = 3600 }
                )
            }

            $record = Resolve-MtDnsName -Name 'selector1._domainkey.contoso.example' -Type CNAME

            $record.Type | Should -Be 'CNAME'
            $record.NameHost | Should -Be 'selector1-contoso-example._domainkey.contoso.onmicrosoft.com'
        }

        It 'passes -Server to Resolve-Dns as the name server' {
            Mock -ModuleName Maester Resolve-Dns { New-DnsResponse }

            Resolve-MtDnsName -Name 'contoso.example' -Type MX -Server '192.0.2.53'

            Should -Invoke Resolve-Dns -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $NameServer -eq '192.0.2.53' }
        }

        It 'throws when the query fails, as Resolve-DnsName -ErrorAction Stop does' {
            Mock -ModuleName Maester Resolve-Dns { New-DnsResponse -HasError -ErrorMessage 'Non-Existent Domain' }

            { Resolve-MtDnsName -Name 'missing.example' -Type MX -ErrorAction Stop } | Should -Throw '*Non-Existent Domain*'
        }

        It 'returns the SOA authority record when the name has no record of the type, as Resolve-DnsName does' {
            Mock -ModuleName Maester Resolve-Dns {
                [pscustomobject]@{
                    HasError    = $false
                    Answers     = @()
                    Authorities = @([pscustomobject]@{ RecordType = 'SOA'; DomainName = 'outbound.example.'; MName = 'ns1.outbound.example.'; RName = 'hostmaster.outbound.example.'; TimeToLive = 300 })
                }
            }

            $records = @(Resolve-MtDnsName -Name 'outbound.example' -Type MX)

            $records.Count | Should -Be 1
            $records[0].Type | Should -Be 'SOA'
            $records[0].Section | Should -Be 'Authority'
            $records[0].PrimaryServer | Should -Be 'ns1.outbound.example'
        }

        It 'writes an error that SilentlyContinue suppresses when the resolver throws, such as on a timeout' {
            Mock -ModuleName Maester Resolve-Dns { throw [System.TimeoutException]::new('The operation has timed out.') }

            { Resolve-MtDnsName -Name 'contoso.example' -Type TXT -ErrorAction Stop } | Should -Throw '*timed out*'
            Resolve-MtDnsName -Name 'contoso.example' -Type TXT -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }

        It 'returns nothing and does not throw with -ErrorAction SilentlyContinue' {
            Mock -ModuleName Maester Resolve-Dns { New-DnsResponse -HasError -ErrorMessage 'Non-Existent Domain' }

            $result = Resolve-MtDnsName -Name 'missing.example' -Type TXT -ErrorAction SilentlyContinue

            $result | Should -BeNullOrEmpty
        }
    }

    Context 'on Windows' -Skip:(-not $IsWindows) {
        It 'calls Resolve-DnsName with the name, type and server' {
            Mock -ModuleName Maester Resolve-DnsName { [pscustomobject]@{ Name = 'contoso.example'; Type = 'MX'; NameExchange = 'mx.contoso.example' } }
            Mock -ModuleName Maester Resolve-Dns { throw 'Resolve-Dns must not be called on Windows.' }

            $record = Resolve-MtDnsName -Name 'contoso.example' -Type MX -Server '192.0.2.53'

            $record.NameExchange | Should -Be 'mx.contoso.example'
            Should -Invoke Resolve-DnsName -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'contoso.example' -and $Type -eq 'MX' -and $Server -eq '192.0.2.53'
            }
        }
    }
}

Describe 'ORCA DNS checks on macOS and Linux' -Tag 'Unit' -Skip:$IsWindows {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

        # Issue 2861: Resolve-DnsName does not exist here. Stub DnsClient-PS's Resolve-Dns when it is not
        # installed so Pester can mock the DNS answers offline.
        $script:CreatedResolveDnsStub = & (Get-Module Maester) {
            if (Get-Command 'Resolve-Dns' -ErrorAction SilentlyContinue) { return $false }
            Set-Item -Path 'Function:script:Resolve-Dns' -Value {
                [CmdletBinding()]
                param($Query, $QueryType, $NameServer)
                throw 'Resolve-Dns must be mocked in this test.'
            }
            $true
        }

        Mock -ModuleName Maester Resolve-Dns -ParameterFilter { $QueryType -eq 'MX' } {
            [pscustomobject]@{
                HasError = $false
                Answers  = @([pscustomobject]@{ RecordType = 'MX'; DomainName = "$Query."; Exchange = 'contoso-example.mail.protection.outlook.com.'; Preference = 0; TimeToLive = 3600 })
            }
        }

        function Invoke-OrcaCheck {
            param([string] $Name, [hashtable] $Config)
            $check = & (Get-Module Maester) { param($Name) New-Object -TypeName $Name } $Name
            $check.Run($Config)
            $check
        }
    }

    AfterAll {
        if ($script:CreatedResolveDnsStub) {
            & (Get-Module Maester) { Remove-Item -Path 'Function:script:Resolve-Dns' -ErrorAction SilentlyContinue }
        }
    }

    It 'ORCA108 runs and gives <Expected> for a mail domain whose DKIM signing enabled is <Enabled>' -ForEach @(
        @{ Enabled = $true; Expected = 'Pass' }
        @{ Enabled = $false; Expected = 'Fail' }
    ) {
        $check = Invoke-OrcaCheck -Name ORCA108 -Config @{
            AcceptedDomains   = @([pscustomobject]@{ Name = 'contoso.example' })
            DkimSigningConfig = @([pscustomobject]@{ Name = 'contoso.example'; Enabled = $Enabled })
        }

        $check.CheckFailed | Should -BeFalse
        $check.Completed | Should -BeTrue
        @($check.Config).Count | Should -Be 1
        $check.Config[0].ConfigItem | Should -Be 'contoso.example'
        "$($check.ResultStandard)" | Should -Be $Expected
        Should -Invoke Resolve-Dns -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Query -eq 'contoso.example' -and $QueryType -eq 'MX' }
    }

    It 'ORCA108_1 runs and gives <Expected> when the selector2 CNAME points to <Selector2Target>' -ForEach @(
        @{ Selector2Target = 'selector2-contoso-example._domainkey.contoso.onmicrosoft.com.'; Expected = 'Pass' }
        @{ Selector2Target = 'selector2.elsewhere.example.'; Expected = 'Fail' }
    ) {
        Mock -ModuleName Maester Resolve-Dns -ParameterFilter { $QueryType -eq 'CNAME' } {
            $target = if ($Query -like 'selector1.*') { 'selector1-contoso-example._domainkey.contoso.onmicrosoft.com.' } else { $Selector2Target }
            [pscustomobject]@{
                HasError = $false
                Answers  = @([pscustomobject]@{ RecordType = 'CNAME'; DomainName = "$Query."; CanonicalName = $target; TimeToLive = 3600 })
            }
        }

        $check = Invoke-OrcaCheck -Name ORCA108_1 -Config @{
            AcceptedDomains   = @([pscustomobject]@{ Name = 'contoso.example' })
            DkimSigningConfig = @([pscustomobject]@{
                    Name           = 'contoso.example'
                    Domain         = 'contoso.example'
                    Enabled        = $true
                    Selector1CNAME = 'selector1-contoso-example._domainkey.contoso.onmicrosoft.com'
                    Selector2CNAME = 'selector2-contoso-example._domainkey.contoso.onmicrosoft.com'
                })
        }

        $check.CheckFailed | Should -BeFalse
        $check.Completed | Should -BeTrue
        @($check.Config).Count | Should -Be 2
        "$($check.Config[0].ResultStandard)" | Should -Be 'Pass'
        "$($check.ResultStandard)" | Should -Be $Expected
    }

    It 'ORCA235 runs and gives <Expected> for the SPF record <Spf>' -ForEach @(
        @{ Spf = 'v=spf1 include:spf.protection.outlook.com -all'; Expected = 'Pass'; HardFail = 'Yes' }
        @{ Spf = 'v=spf1 include:spf.protection.outlook.com ~all'; Expected = 'Fail'; HardFail = 'No' }
    ) {
        Mock -ModuleName Maester Resolve-Dns -ParameterFilter { $QueryType -eq 'TXT' } {
            [pscustomobject]@{
                HasError = $false
                Answers  = @(
                    [pscustomobject]@{ RecordType = 'TXT'; DomainName = "$Query."; Text = @('MS=ms12345678'); TimeToLive = 3600 }
                    [pscustomobject]@{ RecordType = 'TXT'; DomainName = "$Query."; Text = @($Spf); TimeToLive = 3600 }
                )
            }
        }

        $check = Invoke-OrcaCheck -Name ORCA235 -Config @{ AcceptedDomains = @([pscustomobject]@{ Name = 'contoso.example' }) }

        $check.CheckFailed | Should -BeFalse
        $check.Completed | Should -BeTrue
        @($check.Config).Count | Should -Be 1
        $check.Config[0].ConfigItem | Should -Be $Spf
        $check.Config[0].ConfigData | Should -Be $HardFail
        "$($check.ResultStandard)" | Should -Be $Expected
    }
}
