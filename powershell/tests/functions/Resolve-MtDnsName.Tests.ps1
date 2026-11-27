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

Describe 'ORCA DNS checks without Resolve-DnsName' -Tag 'Unit' {
    It '<File> no longer requires Resolve-DnsName and resolves through Resolve-MtDnsName' -ForEach @(
        @{ File = 'check-ORCA108.ps1' }
        @{ File = 'check-ORCA108_1.ps1' }
        @{ File = 'check-ORCA235.ps1' }
    ) {
        $path = Join-Path $PSScriptRoot "../../internal/generated/orca/$File"
        $text = Get-Content -LiteralPath $path -Raw

        $text | Should -Match ([regex]::Escape('!(Get-Command "Resolve-Dns" -ErrorAction:SilentlyContinue)'))
        $text | Should -Not -Match 'Resolve-DnsName -'
        $text | Should -Match 'Resolve-MtDnsName -'
    }
}
