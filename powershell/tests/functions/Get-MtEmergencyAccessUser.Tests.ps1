Describe 'Get-MtEmergencyAccessUser' {
    BeforeAll {
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Get-MtEmergencyAccessUser
    }

    It 'returns configured users and the users in configured groups, each once' {
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount {
            [pscustomobject]@{ ObjectId = 'fa4efa4e-0000-0000-0000-000000000001'; Type = 'user' }
            [pscustomobject]@{ ObjectId = 'fa4efa4e-0000-0000-0000-000000000002'; Type = 'group' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest { [pscustomobject]@{ id = 'a'; userPrincipalName = 'a@contoso.com' } }
        Mock -ModuleName Maester Get-MtGroupMember {
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = 'nested' }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'a'; userPrincipalName = 'a@contoso.com' }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'b'; userPrincipalName = 'b@contoso.com' }
        }

        $result = @(Get-MtEmergencyAccessUser -Account @{ Id = 'configured' })

        $result.id | Should -Be @('a', 'b')
    }

    It 'returns nothing when no accounts are configured' {
        Get-MtEmergencyAccessUser -Account @() | Should -BeNullOrEmpty
    }
}
