BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
}

Describe 'AD certificate template evidence' {
    It 'preserves a DER certificate as binary and returns collections without nesting' {
        InModuleScope Maester {
            $bytes = [byte[]](1, 2, 3)
            (Get-MtPkiProperty ([pscustomobject]@{ cer = $bytes }) cer).GetType() | Should -Be ([byte[]])
            @(Get-MtPkiProperty ([pscustomobject]@{ rows = @(1, 2) }) rows).Count | Should -Be 2
            @(Get-MtPkiProperty ([pscustomobject]@{ rows = @() }) rows).Count | Should -Be 0
            { Get-MtPkiProperty ([pscustomobject]@{}) missing } | Should -Throw '*Missing PKI evidence*'
            { Get-MtPkiProperty ([pscustomobject]@{ missing = $null }) missing } | Should -Throw '*Null PKI evidence*'
        }
    }
    It 'uses exact AD validity intervals and rejects malformed or nonnegative intervals' {
        InModuleScope Maester {
            ConvertFrom-MtAdCertificatePeriod ([BitConverter]::GetBytes(-[timespan]::FromDays(365.5).Ticks)) | Should -Be 365.5
            { ConvertFrom-MtAdCertificatePeriod ([byte[]](1, 2)) } | Should -Throw '*eight bytes*'
            { ConvertFrom-MtAdCertificatePeriod ([BitConverter]::GetBytes(0L)) } | Should -Throw '*invalid*'
        }
    }
    It 'fails a missing published template rather than treating it as an empty inventory' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration { [pscustomobject]@{ EnrollmentTemplates = @('Missing'); CertificateTemplates = @() } }
            { Get-MtAdPublishedCertificateTemplate } | Should -Throw '*could not be resolved*'
        }
    }
    It 'treats a collected empty EKU as unrestricted and absent flags as unknown' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration { [pscustomobject]@{
                    EnrollmentTemplates = @('Unrestricted')
                    CertificateTemplates = @([pscustomobject]@{ name = 'Unrestricted'; distinguishedName = 'CN=Unrestricted'; pKIExtendedKeyUsage = $null })
                } }
            $t = @(Get-MtAdPublishedCertificateTemplate)
            $t.Count | Should -Be 1
            $t[0].Authentication | Should -BeTrue
            $t[0].AuthorizedSignatures | Should -BeNullOrEmpty
            $t[0].IssuanceGated | Should -BeNullOrEmpty
            $t[0].PrivateKeyFlags | Should -BeNullOrEmpty
        }
    }
    It 'rejects a missing EKU projection' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration {
                [pscustomobject]@{ EnrollmentTemplates = @('User'); CertificateTemplates = @([pscustomobject]@{ name = 'User' }) }
            }
            { Get-MtAdPublishedCertificateTemplate } | Should -Throw '*Missing PKI evidence*pKIExtendedKeyUsage*'
        }
    }
    It 'rejects malformed OIDs even alongside a valid EKU' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration {
                [pscustomobject]@{
                    EnrollmentTemplates = @('User')
                    CertificateTemplates = @([pscustomobject]@{ name = 'User'; pKIExtendedKeyUsage = @('1.3.6.1.5.5.7.3.2', '1.40.1') })
                }
            }
            { Get-MtAdPublishedCertificateTemplate } | Should -Throw '*Invalid EKU*'
        }
    }
    It 'does not convert invalid signature counts or flags into evidence of compliance' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration {
                [pscustomobject]@{
                    EnrollmentTemplates = @('User')
                    CertificateTemplates = @([pscustomobject]@{
                            name = 'User'
                            pKIExtendedKeyUsage = '1.3.6.1.5.5.7.3.2'
                            'msPKI-RA-Signature' = -1
                            'msPKI-Enrollment-Flag' = $true
                            'msPKI-Private-Key-Flag' = 4294967296L
                        })
                }
            }
            $record = Get-MtAdPublishedCertificateTemplate
            $record.Authentication | Should -BeTrue
            $record.AuthorizedSignatures | Should -BeNullOrEmpty
            $record.EnrollmentFlags | Should -BeNullOrEmpty
            $record.PrivateKeyFlags | Should -BeNullOrEmpty
            $record.IssuanceGated | Should -BeNullOrEmpty
        }
    }
    It 'distinguishes known issuance gates from a measured absence of both gates' {
        InModuleScope Maester {
            Mock Get-MtAdPkiConfiguration {
                [pscustomobject]@{
                    EnrollmentTemplates = @('Manager', 'Signed', 'Open')
                    CertificateTemplates = @(
                        [pscustomobject]@{ name = 'Manager'; pKIExtendedKeyUsage = $null; 'msPKI-Enrollment-Flag' = 2 }
                        [pscustomobject]@{ name = 'Signed'; pKIExtendedKeyUsage = $null; 'msPKI-RA-Signature' = [Text.Encoding]::UTF8.GetBytes('1') }
                        [pscustomobject]@{ name = 'Open'; pKIExtendedKeyUsage = @(); 'msPKI-RA-Signature' = 0; 'msPKI-Enrollment-Flag' = '0' }
                    )
                }
            }
            $records = @(Get-MtAdPublishedCertificateTemplate)
            $records.Count | Should -Be 3
            $records[0].IssuanceGated | Should -BeTrue
            $records[1].IssuanceGated | Should -BeTrue
            $records[2].IssuanceGated | Should -BeFalse
        }
    }
}
