BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
}

Describe 'Domain controller LDAPS certificate coverage' {
    It 'does not treat an empty directory inventory as successful coverage' {
        InModuleScope Maester {
            Mock Get-MtADDomainState { [pscustomobject]@{ DomainControllers = @() } }
            Mock Get-MtTlsCertificate { throw 'No TLS request should be made' }
            { Get-MtAdDcTlsCertificate } | Should -Throw '*coverage is unknown*'
            Should -Invoke Get-MtTlsCertificate -Times 0
        }
    }
    It 'uses discovered DNS identities and deduplicates the same DC' {
        InModuleScope Maester {
            Mock Get-MtADDomainState { [pscustomobject]@{ DomainControllers = @(
                        [pscustomobject]@{ Name = 'DC1'; DnsHostName = 'dc1.example.test'; DistinguishedName = 'CN=NTDS Settings,CN=DC1' },
                        [pscustomobject]@{ Name = 'DC1'; DnsHostName = 'DC1.EXAMPLE.TEST'; DistinguishedName = 'CN=NTDS Settings,CN=DC1' }
                    ) } }
            Mock Get-MtTlsCertificate { [pscustomobject]@{ Certificate = @{ Thumbprint = 'A' }; Protocol = 'Tls13' } }
            $rows = @(Get-MtAdDcTlsCertificate)
            $rows.Count | Should -Be 1
            $rows[0].Name | Should -Be 'dc1.example.test'
            $rows[0].Certificate.Thumbprint | Should -Be 'A'
            $rows[0].MeasurementError | Should -BeNullOrEmpty
            Should -Invoke Get-MtTlsCertificate -Times 1 -Exactly -ParameterFilter { $Server -eq 'dc1.example.test' -and $Port -eq 636 }
        }
    }
    It 'preserves measured and unreachable DCs in the same result set' {
        InModuleScope Maester {
            Mock Get-MtADDomainState { [pscustomobject]@{ DomainControllers = @(
                        [pscustomobject]@{ DnsHostName = 'dc1.example.test'; DistinguishedName = 'CN=DC1' },
                        [pscustomobject]@{ DnsHostName = 'dc2.example.test'; DistinguishedName = 'CN=DC2' }
                    ) } }
            Mock Get-MtTlsCertificate {
                if ($Server -eq 'dc2.example.test') { throw 'TLS certificate rejected' }
                [pscustomobject]@{ Certificate = @{ Thumbprint = 'A' }; Protocol = 'Tls12' }
            }
            $rows = @(Get-MtAdDcTlsCertificate -MaximumHandshakeSeconds 2)
            $rows.Count | Should -Be 2
            $rows[0].Certificate.Thumbprint | Should -Be 'A'
            $rows[1].Certificate | Should -BeNullOrEmpty
            $rows[1].MeasurementError | Should -Be 'TLS certificate rejected'
            Should -Invoke Get-MtTlsCertificate -Times 2 -Exactly -ParameterFilter { $MaximumHandshakeSeconds -eq 2 }
        }
    }
    It 'retains a DC without a DNS name as unmeasured instead of inventing a target' {
        InModuleScope Maester {
            Mock Get-MtADDomainState { [pscustomobject]@{ DomainControllers = @([pscustomobject]@{ Name = 'DC1'; DnsHostName = ''; DistinguishedName = 'CN=DC1' }) } }
            Mock Get-MtTlsCertificate { throw 'No TLS request should be made' }
            $rows = @(Get-MtAdDcTlsCertificate)
            $rows.Count | Should -Be 1
            $rows[0].Name | Should -Be 'DC1'
            $rows[0].MeasurementError | Should -BeLike '*no DNS host name*'
            Should -Invoke Get-MtTlsCertificate -Times 0
        }
    }
    It 'rejects endpoint-shaped values before opening a TLS connection' {
        InModuleScope Maester {
            { Get-MtTlsCertificate -Server 'https://dc1.example.test/' } | Should -Throw '*DNS host name*'
            { Get-MtTlsCertificate -Server 'dc1.example.test:636' } | Should -Throw '*DNS host name*'
            { Get-MtTlsCertificate -Server 'user@dc1.example.test' } | Should -Throw '*DNS host name*'
        }
    }
    It 'reports unmeasured targets without a successful congratulatory message' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            $row = [pscustomobject]@{ Name = 'DC1'; Id = 'CN=DC1'; Observed = 'Not measured'; Expected = 'Verified TLS'; Compliant = $false; Status = 'Investigate' }
            Add-MtPkiResultDetail -Rows @($row) -Summary 'LDAPS inventory.' | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -notlike 'Well done*' -and $Result -like '*DC1*Investigate*' }
        }
    }
}

Describe 'Explicit scope for TLS inventory' {
    It 'skips LDAPS before reading the directory when only AD is connected' {
        Mock Get-MtAdDcTlsCertificate -ModuleName Maester { throw 'Unexpected inventory' }
        $config = @{ Environment = @{ Services = @{ ActiveDirectory = $true } } }
        $row = Invoke-MtTest -Id AD-PKI-12 -Config $config
        $row.Result.ToString() | Should -Be Skipped
        Should -Invoke Get-MtAdDcTlsCertificate -ModuleName Maester -Times 0 -Exactly
    }

    It 'skips TLS without any explicitly configured endpoint' {
        Mock Get-MtTlsHandshake -ModuleName Maester { throw 'Unexpected connection' }
        $row = Invoke-MtTest -Id MT.1308
        $row.Result.ToString() | Should -Be Skipped
        Should -Invoke Get-MtTlsHandshake -ModuleName Maester -Times 0 -Exactly
    }
}
