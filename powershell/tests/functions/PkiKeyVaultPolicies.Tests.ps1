BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
}

Describe 'Key Vault certificate policy outcomes' {
    BeforeEach {
        $script:runConfig = @{ Environment = @{ Services = @{ Azure = $true } } }
        $script:policy = @{
            key_props = @{ exportable = $false; reuse_key = $false }
            lifetime_actions = @(@{ action = @{ action_type = 'AutoRenew' }; trigger = @{ days_before_expiry = 30 } })
        }
        Mock Get-MtKeyVaultCertificate -ModuleName Maester {
            [pscustomobject]@{ Name = 'example'; Id = 'example'; Policy = $script:policy }
        }
    }

    It 'accepts a non-exportable rotating key with an early renewal action for <Id>' -ForEach @(
        @{ Id = 'MT.1304' }
        @{ Id = 'MT.1305' }
        @{ Id = 'MT.1306' }
    ) {
        $row = Invoke-MtTest -Id $Id -Config $script:runConfig
        $row.Result.ToString() | Should -Be Passed
    }

    It 'reports an exportable key' {
        $script:policy.key_props.exportable = $true
        (Invoke-MtTest -Id MT.1304 -Config $script:runConfig).Result.ToString() | Should -Be Failed
    }

    It 'reports a policy that reuses the same key on renewal' {
        $script:policy.key_props.reuse_key = $true
        (Invoke-MtTest -Id MT.1305 -Config $script:runConfig).Result.ToString() | Should -Be Failed
    }

    It 'reports a renewal policy without an early action' {
        $script:policy.lifetime_actions = @()
        (Invoke-MtTest -Id MT.1306 -Config $script:runConfig).Result.ToString() | Should -Be Failed
    }

    It 'rejects malformed evidence without converting a string to a Boolean' {
        $script:policy.key_props.exportable = 'false'
        (Invoke-MtTest -Id MT.1304 -Config $script:runConfig).Result.ToString() | Should -Be Error
    }
}
