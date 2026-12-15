BeforeAll { Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue }

Describe 'MT.1002 Test-MtAppManagementPolicyEnabled' {
    BeforeDiscovery {
        $enabledPassword = [pscustomobject]@{ restrictionType = 'passwordLifetime'; state = 'enabled'; maxLifetime = 'P365D' }
        $disabledPassword = [pscustomobject]@{ restrictionType = 'passwordAddition'; state = 'disabled' }
        $enabledCertificate = [pscustomobject]@{ restrictionType = 'asymmetricKeyLifetime'; state = 'enabled'; maxLifetime = 'P365D' }
        $disabledCertificate = [pscustomobject]@{ restrictionType = 'asymmetricKeyLifetime'; state = 'disabled'; maxLifetime = 'P365D' }
        $identifierUris = [pscustomobject]@{ uriAdditionWithoutUniqueTenantIdentifier = [pscustomobject]@{ state = 'enabled'; isStateSetByMicrosoft = $true } }
        function New-TestPolicy ([bool]$IsEnabled, [object[]]$AppPasswords = @(), [object[]]$ServicePrincipalCertificates = @(), $IdentifierUris = $null) {
            [pscustomobject]@{
                isEnabled                    = $IsEnabled
                applicationRestrictions      = [pscustomobject]@{ passwordCredentials = $AppPasswords; keyCredentials = @(); identifierUris = $IdentifierUris }
                servicePrincipalRestrictions = [pscustomobject]@{ passwordCredentials = @(); keyCredentials = $ServicePrincipalCertificates }
            }
        }
        $passing = @(
            @{ Case = 'a password restriction for apps is enabled'; Policy = New-TestPolicy $true -AppPasswords $enabledPassword, $disabledPassword }
            @{ Case = 'only a certificate restriction for service principals is enabled'; Policy = New-TestPolicy $true -ServicePrincipalCertificates $enabledCertificate }
        )
        $failing = @(
            @{ Case = 'the policy is disabled'; Policy = New-TestPolicy $false -AppPasswords $enabledPassword }
            @{ Case = 'only an identifier URI restriction is enabled'; Policy = New-TestPolicy $true -IdentifierUris $identifierUris }
            @{ Case = 'every password and certificate restriction is disabled'; Policy = New-TestPolicy $true -AppPasswords $disabledPassword -ServicePrincipalCertificates $disabledCertificate }
        )
    }

    It 'Passes when the policy is enabled and <Case>' -ForEach $passing {
        InModuleScope Maester -Parameters @{ Policy = $Policy } {
            Mock Add-MtTestResultDetail {}
            Mock Invoke-MtGraphRequest { $Policy }
            Test-MtAppManagementPolicyEnabled | Should -BeTrue
        }
    }

    It 'Fails when <Case>' -ForEach $failing {
        InModuleScope Maester -Parameters @{ Policy = $Policy } {
            Mock Add-MtTestResultDetail {}
            Mock Invoke-MtGraphRequest { $Policy }
            Test-MtAppManagementPolicyEnabled | Should -BeExactly $false
        }
    }

    It 'Says why it fails when the policy is enabled without a password or certificate restriction' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Invoke-MtGraphRequest { [pscustomobject]@{ isEnabled = $true; applicationRestrictions = [pscustomobject]@{ passwordCredentials = @(); keyCredentials = @() } } }
            Test-MtAppManagementPolicyEnabled | Out-Null
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -like '*enabled, but no password or certificate restriction*' }
        }
    }
}
