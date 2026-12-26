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

Describe 'Invoke-MtAzureResourceGraphRequest' -Tag 'Unit' {
    BeforeEach {
        Clear-MtGraphCache
        Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }
    }

    It 'returns the rows of a successful query' {
        Mock -ModuleName Maester Invoke-AzRestMethod { [pscustomobject]@{ StatusCode = 200; Content = '{"data":[{"name":"v1"},{"name":"v2"}]}' } }

        $result = Invoke-MtAzureResourceGraphRequest -Query 'Resources'

        $result.name | Should -Be @('v1', 'v2')
    }

    It 'caches query results, preserves the cached snapshot on -DisableCache, and refreshes after Clear-MtGraphCache' {
        $script:queryCalls = 0
        Mock -ModuleName Maester Invoke-AzRestMethod {
            $script:queryCalls++
            [pscustomobject]@{ StatusCode = 200; Content = "{`"data`":[{`"name`":`"run-$($script:queryCalls)`"}]}" }
        }

        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').name | Should -Be @('run-1')
        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').name | Should -Be @('run-1')
        Should -Invoke Invoke-AzRestMethod -ModuleName Maester -Times 1 -Exactly

        (Invoke-MtAzureResourceGraphRequest -Query 'Resources' -DisableCache).name | Should -Be @('run-2')
        # Bypassing the cache must not overwrite the previously cached session snapshot.
        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').name | Should -Be @('run-1')
        Clear-MtGraphCache
        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').name | Should -Be @('run-3')
        Should -Invoke Invoke-AzRestMethod -ModuleName Maester -Times 3 -Exactly
    }

    It 'treats KQL query cache keys as case-sensitive' {
        Mock -ModuleName Maester Invoke-AzRestMethod {
            param($Payload)
            $q = ($Payload | ConvertFrom-Json).query
            $val = if ($q -cmatch "'Prod'") { 'upper-prod' } else { 'lower-prod' }
            [pscustomobject]@{ StatusCode = 200; Content = "{`"data`":[{`"name`":`"$val`"}]}" }
        }

        (Invoke-MtAzureResourceGraphRequest -Query "Resources | where name == 'Prod'").name | Should -Be @('upper-prod')
        (Invoke-MtAzureResourceGraphRequest -Query "Resources | where name == 'prod'").name | Should -Be @('lower-prod')
        Should -Invoke Invoke-AzRestMethod -ModuleName Maester -Times 2 -Exactly
    }

    It 'isolates cached Resource Graph results across Azure tenants and accounts' {
        $script:rgTenant = 'tenant-a'
        Mock -ModuleName Maester Get-AzContext {
            [pscustomobject]@{
                Tenant      = [pscustomobject]@{ Id = $script:rgTenant }
                Account     = [pscustomobject]@{ Id = 'admin@contoso.com' }
                Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' }
            }
        }
        Mock -ModuleName Maester Invoke-AzRestMethod {
            [pscustomobject]@{ StatusCode = 200; Content = "{`"data`":[{`"tenant`":`"$($script:rgTenant)`"}]}" }
        }

        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').tenant | Should -Be @('tenant-a')
        $script:rgTenant = 'tenant-b'
        (Invoke-MtAzureResourceGraphRequest -Query 'Resources').tenant | Should -Be @('tenant-b')
        Should -Invoke Invoke-AzRestMethod -ModuleName Maester -Times 2 -Exactly
    }

    It 'throws on a <Status> response instead of returning nothing' -ForEach @(
        @{ Status = 403 }
        @{ Status = 429 }
        @{ Status = 500 }
    ) {
        Mock -ModuleName Maester Invoke-AzRestMethod { [pscustomobject]@{ StatusCode = $Status; Content = '{"error":"denied"}' } }.GetNewClosure()

        { Invoke-MtAzureResourceGraphRequest -Query 'Resources' } | Should -Throw "*Status code: $Status*"
    }
}
