Describe 'Active Directory computer inventory baselines' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name @(
            'Test-MtAdComputerCreatorSidCount'
            'Test-MtAdComputerSidHistoryCount'
            'Test-MtAdComputerDnsHostNameCount'
        )
    }

    BeforeEach {
        $script:Detail = $null
        $script:State = [pscustomobject]@{
            Computers = @(
                [pscustomobject]@{ Name = 'client'; Enabled = $true; CreatorSid = $null; SidHistory = @(); DnsHostName = 'client.example.com'; OperatingSystem = 'Client' }
            )
        }
        Mock -ModuleName Maester Get-MtADDomainState { $script:State }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, [switch] $Investigate)
            $script:Detail = [pscustomobject]@{ Text = $Result; Investigate = $Investigate.IsPresent }
        }
    }

    Context '<Id>' -ForEach @(
        @{ Id = 'AD-COMP-03'; Check = 'Test-MtAdComputerCreatorSidCount'; Baseline = @{ EnforceBaseline = $true }; Field = 'CreatorSid'; Finding = 'S-1-5-21-1-2-3-1100'; Metric = 'Computers with CreatorSid' }
        @{ Id = 'AD-COMP-05'; Check = 'Test-MtAdComputerSidHistoryCount'; Baseline = @{ EnforceBaseline = $true }; Field = 'SidHistory'; Finding = @('S-1-5-21-1-2-3-1100', 'S-1-5-21-1-2-3-1101'); Metric = 'Computers with SID History' }
        @{ Id = 'AD-DCOMP-07'; Check = 'Test-MtAdComputerDnsHostNameCount'; Baseline = @{ RequireDnsHostName = $true }; Field = 'DnsHostName'; Finding = ''; Metric = 'Computers without DNS Host Name' }
    ) {
        It 'reports Investigate by default even when findings exist' {
            $script:State.Computers[0].$Field = $Finding
            & $Check | Out-Null
            $script:Detail.Investigate | Should -BeTrue
            $script:Detail.Text | Should -BeLike "*| $Metric | 1 |*"
        }

        It 'passes the opt-in baseline with clean evidence' {
            (& $Check @Baseline) | Should -BeTrue
            $script:Detail.Investigate | Should -BeFalse
            $script:Detail.Text | Should -BeLike "*| $Metric | 0 |*"
        }

        It 'fails the opt-in baseline with findings and reports the count' {
            $script:State.Computers[0].$Field = $Finding
            (& $Check @Baseline) | Should -BeFalse
            $script:Detail.Investigate | Should -BeFalse
            $script:Detail.Text | Should -BeLike "*| $Metric | 1 |*"
        }

        It 'does not pass or fail the baseline when the field was not collected' {
            $script:State.Computers[0].PSObject.Properties.Remove($Field)
            (& $Check @Baseline) | Should -BeNullOrEmpty
            $script:Detail.Investigate | Should -BeTrue
            $script:Detail.Text | Should -Not -BeLike "*| $Metric |*"
        }

        It 'does not pass or fail the baseline when the inventory is empty' {
            $script:State.Computers = @()
            (& $Check @Baseline) | Should -BeNullOrEmpty
            $script:Detail.Investigate | Should -BeTrue
        }

        It 'preserves the error when the inventory is unavailable' {
            $script:State.Computers = $null
            { & $Check @Baseline } | Should -Throw '*Computer inventory is required*'
        }
    }

    It 'exposes an off-by-default DNS host name requirement in the native catalog' {
        $test = Get-MtTest -Id AD-DCOMP-07
        $test.IsValid | Should -BeTrue
        $parameter = $test.Parameters | Where-Object Name -eq 'RequireDnsHostName'
        $parameter.Type | Should -Be 'switch'
        $parameter.Default | Should -BeFalse
    }

    It 'checks CreatorSid only on enabled computers and does not assume an unknown state is disabled' {
        $script:State.Computers[0].CreatorSid = 'S-1-5-21-1-2-3-1100'
        $script:State.Computers[0].Enabled = $false
        Test-MtAdComputerCreatorSidCount -EnforceBaseline $true | Should -BeTrue
        $script:Detail.Investigate | Should -BeFalse

        $script:State.Computers[0].Enabled = $null
        Test-MtAdComputerCreatorSidCount -EnforceBaseline $true | Should -BeNullOrEmpty
        $script:Detail.Investigate | Should -BeTrue
    }
}
