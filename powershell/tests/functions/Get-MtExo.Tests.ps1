Describe 'Get-MtExo' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force

        if (-not (Get-Command Get-ConnectionInformation -ErrorAction SilentlyContinue)) {
            function global:Get-ConnectionInformation { }
        }

        New-Module -Name tmpEXO_restricted_mttest -ScriptBlock {
            function Get-OrganizationConfig { }
        } | Import-Module -Global -Force
        # Connect-ExchangeOnline and Connect-IPPSSession each import a temporary module that exports
        # Get-AdminAuditLogConfig. The Security & Compliance copy is imported last, so an unqualified
        # call resolves to it and reports audit log ingestion as disabled (#1802).
        New-Module -Name tmpEXO_mttest -ScriptBlock {
            function Get-AdminAuditLogConfig { [PSCustomObject]@{ Name = 'Admin Audit Log Settings'; UnifiedAuditLogIngestionEnabled = $true } }
        } | Import-Module -Global -Force
        New-Module -Name tmpEOP_mttest -ScriptBlock {
            function Get-AdminAuditLogConfig { [PSCustomObject]@{ Name = 'Admin Audit Log Settings'; UnifiedAuditLogIngestionEnabled = $false } }
        } | Import-Module -Global -Force
        New-Module -Name tmpEXO_vip_mttest -ScriptBlock {
            function Get-User {
                [CmdletBinding()]
                param([switch]$IsVIP, [string]$ResultSize)
                [PSCustomObject]@{ UserPrincipalName = 'vip@example.test'; IsVIP = $IsVIP.IsPresent; ResultSize = $ResultSize }
            }
        } | Import-Module -Global -Force
        New-Module -Name tmpEXO_audit_mttest -ScriptBlock {
            function Get-UnifiedAuditLogRetentionPolicy { }
        } | Import-Module -Global -Force
        New-Module -Name tmpEXO_domain_mttest -ScriptBlock {
            function Get-AcceptedDomain {
                [CmdletBinding()]
                param([string]$ResultSize)
                [PSCustomObject]@{ Name = 'contoso.com'; ResultSize = $ResultSize }
            }
        } | Import-Module -Global -Force
    }

    AfterAll {
        Remove-Module tmpEXO_restricted_mttest, tmpEXO_mttest, tmpEOP_mttest, tmpEXO_vip_mttest, tmpEXO_audit_mttest, tmpEXO_domain_mttest -Force -ErrorAction SilentlyContinue
        Clear-MtExoCache
    }

    BeforeEach {
        Clear-MtExoCache
    }

    It 'Skips an earlier Exchange Online module that does not export the command' {
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ Name = 'ExchangeOnline_1'; IsEopSession = $false; State = 'Connected'; ModuleName = (Join-Path ([IO.Path]::GetTempPath()) 'tmpEXO_restricted_mttest') }
            [PSCustomObject]@{ Name = 'ExchangeOnline_2'; IsEopSession = $false; State = 'Connected'; ModuleName = (Join-Path ([IO.Path]::GetTempPath()) 'tmpEXO_mttest') }
            [PSCustomObject]@{ Name = 'ExchangeOnline_3'; IsEopSession = $true; State = 'Connected'; ModuleName = (Join-Path ([IO.Path]::GetTempPath()) 'tmpEOP_mttest') }
        }

        (Get-MtExo -Request AdminAuditLogConfig).UnifiedAuditLogIngestionEnabled | Should -BeTrue
    }

    It 'never uses the Security & Compliance audit command without a connected Exchange Online export' {
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ Name = 'ExchangeOnline_2'; IsEopSession = $true; State = 'Connected'; ModuleName = 'tmpEOP_mttest' }
        }

        { Get-MtExo -Request AdminAuditLogConfig } | Should -Throw -ErrorId 'MtExoAuditCommandUnavailable'
        InModuleScope Maester { $__MtSession.ExoCache.ContainsKey('AdminAuditLogConfig') | Should -BeFalse }
    }

    It 'skips all three checks when Exchange Online omits the audit command and Security & Compliance exports it' {
        Mock -ModuleName Maester Get-MgContext {}
        Mock -ModuleName Maester Test-MtConnection { $Service -contains 'ExchangeOnline' }
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ IsEopSession = $false; State = 'Connected'; ModuleName = 'tmpEXO_restricted_mttest' }
            [PSCustomObject]@{ IsEopSession = $true; State = 'Connected'; ModuleName = 'tmpEOP_mttest' }
        }

        $rows = @(Invoke-MtTest -Id 'CIS.M365.3.1.1', 'CISA.MS.SECURITYSUITE.5.1', 'MT.1172' -Config @{})
        $rows.Count | Should -Be 3
        foreach ($row in $rows) {
            $row.Result | Should -Be 'Skipped' -Because $row.Id
            $row.ResultDetail.TestSkipped | Should -Be 'NotSupported'
            $row.ResultDetail.TestResult | Should -Match 'Get-AdminAuditLogConfig'
        }
    }

    It 'rejects incomplete connection information instead of trusting an unverified audit command' {
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ State = 'Connected'; ModuleName = 'tmpEXO_mttest' }
        }

        { Get-MtExo -Request AdminAuditLogConfig } | Should -Throw '*connection information*'
    }

    It 'keeps the REST <Status> error when only Security & Compliance exports the audit command' -ForEach @(
        @{ Status = 403 }
        @{ Status = 503 }
    ) {
        Mock -ModuleName Maester Test-MtServiceRestUsable { $true }
        Mock -ModuleName Maester Invoke-MtServiceCommand {
            $exception = [Exception]::new("REST $Status")
            $exception | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = $Status })
            throw $exception
        }
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ IsEopSession = $true; State = 'Connected'; ModuleName = 'tmpEOP_mttest' }
        }

        $caught = { Get-MtExo -Request AdminAuditLogConfig } | Should -Throw "*REST $Status*" -PassThru
        $caught.Exception.Response.StatusCode | Should -Be $Status
        InModuleScope Maester { $__MtSession.ExoCache.ContainsKey('AdminAuditLogConfig') | Should -BeFalse }
    }

    It 'reads and caches the qualified Exchange Online command after a REST failure' {
        Mock -ModuleName Maester Test-MtServiceRestUsable { $true }
        Mock -ModuleName Maester Invoke-MtServiceCommand { throw 'REST 503' }
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{ IsEopSession = $true; State = 'Connected'; ModuleName = 'tmpEOP_mttest' }
            [PSCustomObject]@{ IsEopSession = $false; State = 'Connected'; ModuleName = 'tmpEXO_mttest' }
        }

        $config = Get-MtExo -Request AdminAuditLogConfig -WarningVariable warned -WarningAction SilentlyContinue
        $config.UnifiedAuditLogIngestionEnabled | Should -BeTrue
        "$warned" | Should -Match 'REST 503'
        (Get-MtExo -Request AdminAuditLogConfig).UnifiedAuditLogIngestionEnabled | Should -BeTrue
        Should -Invoke -ModuleName Maester Invoke-MtServiceCommand -Times 1 -Exactly
    }

    It 'Finds a connected Exchange Online module that exports Get-User with IsVIP' {
        Mock -ModuleName Maester Get-ConnectionInformation {
            [PSCustomObject]@{
                IsEopSession = $false
                State        = 'Connected'
                ModuleName   = Join-Path ([IO.Path]::GetTempPath()) 'tmpEXO_restricted_mttest'
            }
            [PSCustomObject]@{
                IsEopSession = $false
                State        = 'Connected'
                ModuleName   = Join-Path ([IO.Path]::GetTempPath()) 'tmpEXO_vip_mttest'
            }
        }

        $vipUsers = @(Get-MtExo -Request VipUser)
        $vipUsers.Count | Should -Be 1
        $vipUsers[0].UserPrincipalName | Should -Be 'vip@example.test'
        $vipUsers[0].IsVIP | Should -BeTrue
        $vipUsers[0].ResultSize | Should -Be 'Unlimited'
    }

    It 'caches unified audit log retention policy results' {
        Mock -ModuleName Maester Get-UnifiedAuditLogRetentionPolicy {
            [PSCustomObject]@{ Identity = 'Default'; RetentionDuration = 'TwelveMonths' }
        }

        $first = Get-MtExo -Request UnifiedAuditLogRetentionPolicy
        $second = Get-MtExo -Request UnifiedAuditLogRetentionPolicy

        $first.RetentionDuration | Should -Be 'TwelveMonths'
        $second.RetentionDuration | Should -Be 'TwelveMonths'
        Should -Invoke -ModuleName Maester Get-UnifiedAuditLogRetentionPolicy -Times 1 -Exactly
    }

    It 'Requests every accepted domain' {
        $domains = @(Get-MtExo -Request AcceptedDomain)

        $domains.Count | Should -Be 1
        $domains[0].ResultSize | Should -Be 'Unlimited'
    }
}
