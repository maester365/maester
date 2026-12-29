BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'Clear-ModuleVariable — GitHub session lifecycle' {
    BeforeEach {
        InModuleScope Maester {
            $__MtSession.GitHubConnection = [PSCustomObject]@{ Connected = $true; Organization = 'myorg' }
            $__MtSession.GitHubAuthHeader = @{ Authorization = 'Bearer testtoken' }
            $__MtSession.GitHubCache      = @{ somekey = 'cached-value' }
        }

    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.GitHubConnection = $null
            $__MtSession.GitHubAuthHeader = $null
            $__MtSession.GitHubCache      = @{}
        }
    }

    Describe 'Clear-ModuleVariable — Power Platform connection lifecycle' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.PowerPlatformConnection = [pscustomobject]@{ Connected = $true }
                $__MtSession.PowerPlatformCache = @{ TenantSettings = [pscustomobject]@{ setting = $true } }
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.PowerPlatformConnection = $null
                $__MtSession.PowerPlatformCache = @{}
            }
        }

        It 'preserves the connection-held state and clears only response data' {
            InModuleScope Maester {
                Clear-ModuleVariable
                $__MtSession.PowerPlatformConnection.Connected | Should -BeTrue
                $__MtSession.PowerPlatformCache.Count | Should -Be 0
            }
        }
    }

    Describe 'Clear-ModuleVariable — Microsoft Fabric connection lifecycle' {
        BeforeEach {
            InModuleScope Maester {
                $__MtSession.FabricConnection = [pscustomobject]@{ Connected = $true }
                $__MtSession.FabricCache = @{ TenantSettings = @([pscustomobject]@{ settingName = 'Test' }) }
            }
        }

        AfterEach {
            InModuleScope Maester {
                $__MtSession.FabricConnection = $null
                $__MtSession.FabricCache = @{}
            }
        }

        It 'preserves the connection-held state and clears only response data' {
            InModuleScope Maester {
                Clear-ModuleVariable
                $__MtSession.FabricConnection.Connected | Should -BeTrue
                $__MtSession.FabricCache.Count | Should -Be 0
            }
        }
    }

    It 'Preserves GitHubConnection after Clear-ModuleVariable' {
        InModuleScope Maester {
            Clear-ModuleVariable
            $__MtSession.GitHubConnection | Should -Not -BeNullOrEmpty
            $__MtSession.GitHubConnection.Connected | Should -BeTrue
        }
    }

    It 'Preserves GitHubAuthHeader after Clear-ModuleVariable' {
        InModuleScope Maester {
            Clear-ModuleVariable
            $__MtSession.GitHubAuthHeader | Should -Not -BeNullOrEmpty
            $__MtSession.GitHubAuthHeader['Authorization'] | Should -Be 'Bearer testtoken'
        }
    }

    It 'Resets GitHubCache to empty after Clear-ModuleVariable' {
        InModuleScope Maester {
            Clear-ModuleVariable
            $__MtSession.GitHubCache.Count | Should -Be 0
        }
    }

    It 'Test-MtConnection GitHub still returns True after Clear-ModuleVariable' {
        InModuleScope Maester {
            Clear-ModuleVariable
            Test-MtConnection -Service GitHub | Should -BeTrue
        }
    }
}

Describe 'Clear-ModuleVariable - Teams API cache lifecycle' {
    It 'Clears per-run Teams settings but preserves the connected unified settings token and tenant' {
        InModuleScope Maester {
            $__MtSession.TeamsCache = @{ 'UnifiedAppSettings:tenant' = @('setting') }
            $__MtSession.TeamsUnifiedSettingsAccessToken = 'connected-token'
            $__MtSession.TeamsUnifiedSettingsTenantId = '11111111-1111-1111-1111-111111111111'
            Clear-ModuleVariable

            $__MtSession.TeamsCache.Count | Should -Be 0
            $__MtSession.TeamsUnifiedSettingsAccessToken | Should -Be 'connected-token'
            $__MtSession.TeamsUnifiedSettingsTenantId | Should -Be '11111111-1111-1111-1111-111111111111'
        }
    }
}

Describe 'Clear-ModuleVariable - Azure session cache lifecycle' {
    It 'Clears $__MtSession.AzureCache on Clear-ModuleVariable and Clear-MtGraphCache and keeps keys case-sensitive' {
        InModuleScope Maester {
            $__MtSession.AzureCache['ARG|Prod'] = 'upper'
            Clear-ModuleVariable
            $__MtSession.AzureCache.Count | Should -Be 0
            $__MtSession.AzureCache['ARG|Prod'] = 'upper'
            $__MtSession.AzureCache['ARG|prod'] = 'lower'
            $__MtSession.AzureCache['ARG|Prod'] | Should -Be 'upper'
            $__MtSession.AzureCache['ARG|prod'] | Should -Be 'lower'

            Clear-MtGraphCache
            $__MtSession.AzureCache.Count | Should -Be 0
            $__MtSession.AzureCache['ARG|Prod'] = 'upper'
            $__MtSession.AzureCache['ARG|prod'] = 'lower'
            $__MtSession.AzureCache['ARG|Prod'] | Should -Be 'upper'
            $__MtSession.AzureCache['ARG|prod'] | Should -Be 'lower'
        }
    }
}
