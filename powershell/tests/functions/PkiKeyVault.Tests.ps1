BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    $script:createdStubs = @()
    foreach ($cmd in 'Invoke-AzRestMethod', 'Get-AzContext') {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
            New-Item -Path "function:global:$cmd" -Value { } | Out-Null
            $script:createdStubs += $cmd
        }
    }
}

AfterAll {
    foreach ($cmd in $script:createdStubs) {
        Remove-Item -Path "function:global:$cmd" -ErrorAction SilentlyContinue
    }
}

Describe 'Key Vault certificate transport boundaries' {
    BeforeAll {
        InModuleScope Maester {
            $script:__MtSession.PkiCache = @{}
        }
    }
    It 'rejects untrusted origins and certificate redirects before issuing an HTTP request' {
        InModuleScope Maester {
            Mock Get-AzContext { [pscustomobject]@{ Environment = @{ Name = 'AzureCloud'; AzureKeyVaultDnsSuffix = 'vault.azure.net' }; Tenant = @{ Id = 't' }; Account = @{ Id = 'u' }; Subscription = @{ Id = 's' } } }
            Mock Invoke-AzRestMethod { throw 'No HTTP request is permitted in this test' }
            { Invoke-MtKeyVaultCertificateRead -VaultUri 'https://example.org/' -Uri 'https://example.org/certificates?api-version=7.4' } | Should -Throw '*connected Azure cloud*'
            { Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri 'https://evil.vault.azure.net/certificates' } | Should -Throw '*outside*'
            { Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri 'https://test.vault.azure.net/secrets' } | Should -Throw '*outside*'
            Should -Invoke Invoke-AzRestMethod -Times 0
        }
    }
    It 'partitions cached public certificate responses by Azure identity and tenant' {
        InModuleScope Maester {
            Mock Get-AzContext { [pscustomobject]@{ Environment = @{ Name = 'AzureCloud'; AzureKeyVaultDnsSuffix = 'vault.azure.net' }; Tenant = @{ Id = 't' }; Account = @{ Id = 'u' }; Subscription = @{ Id = 's' } } }
            Mock Invoke-AzRestMethod { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[]}' } }
            $uri = 'https://test.vault.azure.net/certificates?api-version=7.4'
            $null = Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri $uri
            $null = Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri $uri
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly
            Mock Get-AzContext { [pscustomobject]@{ Environment = @{ Name = 'AzureCloud'; AzureKeyVaultDnsSuffix = 'vault.azure.net' }; Tenant = @{ Id = 'other' }; Account = @{ Id = 'u' }; Subscription = @{ Id = 's' } } }
            $null = Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri $uri
            Should -Invoke Invoke-AzRestMethod -Times 2 -Exactly
        }
    }
    It 'does not cache an authorization failure as an empty certificate list' {
        InModuleScope Maester {
            Mock Get-AzContext { [pscustomobject]@{ Environment = @{ Name = 'AzureCloud'; AzureKeyVaultDnsSuffix = 'vault.azure.net' }; Tenant = @{ Id = 'denied' }; Account = @{ Id = 'u' }; Subscription = @{ Id = 's' } } }
            Mock Invoke-AzRestMethod { [pscustomobject]@{ StatusCode = 403; Content = '{}' } }
            { Invoke-MtKeyVaultCertificateRead -VaultUri 'https://test.vault.azure.net/' -Uri 'https://test.vault.azure.net/certificates?api-version=7.4' } | Should -Throw '*HTTP 403*'
        }
    }
}
