Describe 'Get-MtGraphScope' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
    }

    It 'Includes AccessReview.Read.All in default scopes' {
        $scopes = Get-MtGraphScope

        $scopes | Should -Contain 'AccessReview.Read.All'
    }

    It 'Keeps AccessReview.Read.All before AuditLog.Read.All' {
        $scopes = Get-MtGraphScope
        $accessReviewIndex = [array]::IndexOf($scopes, 'AccessReview.Read.All')
        $auditLogIndex = [array]::IndexOf($scopes, 'AuditLog.Read.All')

        $accessReviewIndex | Should -BeLessThan $auditLogIndex
    }

    It 'Includes EntitlementManagement.Read.All in default scopes' {
        $scopes = Get-MtGraphScope

        $scopes | Should -Contain 'EntitlementManagement.Read.All'
    }

    It 'Excludes Agent ID read permissions from default scopes' {
        $scopes = Get-MtGraphScope

        $scopes | Should -Not -Contain 'AgentIdentity.Read.All'
        $scopes | Should -Not -Contain 'AgentIdentityBlueprint.Read.All'
        $scopes | Should -Not -Contain 'AgentIdentityBlueprintPrincipal.Read.All'
        $scopes | Should -Not -Contain 'Application.Read.All'
        $scopes | Should -Not -Contain 'IdentityRiskyAgent.Read.All'
        $scopes | Should -Not -Contain 'SecurityEvents.Read.All'
        $scopes | Should -Not -Contain 'IdentityRiskyServicePrincipal.Read.All'
        $scopes | Should -Not -Contain 'IdentityRiskyUser.Read.All'
        $scopes | Should -Contain 'Directory.Read.All'
        $scopes | Should -Not -Contain 'User.ReadBasic.All'
    }

    It 'Includes Agent ID read permissions with IncludePreview' {
        $scopes = Get-MtGraphScope -IncludePreview

        $scopes | Should -Contain 'AgentIdentity.Read.All'
        $scopes | Should -Contain 'AgentIdentityBlueprint.Read.All'
        $scopes | Should -Contain 'AgentIdentityBlueprintPrincipal.Read.All'
        $scopes | Should -Contain 'SecurityEvents.Read.All'
        $scopes | Should -Contain 'Application.Read.All'
        $scopes | Should -Contain 'IdentityRiskyAgent.Read.All'
        $scopes | Should -Contain 'IdentityRiskyServicePrincipal.Read.All'
        $scopes | Should -Contain 'IdentityRiskyUser.Read.All'
        $scopes | Should -Contain 'AuditLog.Read.All'

        $agentIdentityIndex = [array]::IndexOf($scopes, 'AgentIdentity.Read.All')
        $BlueprintIndex = [array]::IndexOf($scopes, 'AgentIdentityBlueprint.Read.All')
        $blueprintPrincipalIndex = [array]::IndexOf(
            $scopes,
            'AgentIdentityBlueprintPrincipal.Read.All'
        )
        $applicationIndex = [array]::IndexOf($scopes, 'Application.Read.All')
        $auditLogIndex = [array]::IndexOf($scopes, 'AuditLog.Read.All')

        $agentIdentityIndex | Should -BeLessThan $BlueprintIndex
        $BlueprintIndex | Should -BeLessThan $blueprintPrincipalIndex
        $blueprintPrincipalIndex | Should -BeLessThan $applicationIndex
        $applicationIndex | Should -BeLessThan $auditLogIndex
    }

    It 'Includes Tenant Governance and configuration monitoring scopes only with IncludePreview' {
        $tenantScopes = @(
            'ConfigurationMonitoring.Read.All'
            'CrossTenantInformation.ReadBasic.All'
            'RemoteTenantGroups.Read.All'
            'TenantGovernance-RelatedTenant.Read.All'
            'TenantGovernance-Relationship.Read.All'
        )
        $default = Get-MtGraphScope
        $preview = Get-MtGraphScope -IncludePreview

        foreach ($scope in $tenantScopes) {
            $default | Should -Not -Contain $scope
            $preview | Should -Contain $scope
        }
    }

    It 'Returns no scope twice with <Name>' -ForEach @(
        @{ Name = 'no switches'; Parameters = @{} }
        @{ Name = 'IncludePreview'; Parameters = @{ IncludePreview = $true } }
        @{ Name = 'Backup'; Parameters = @{ Backup = $true } }
        @{ Name = 'all switches'; Parameters = @{ IncludePreview = $true; Privileged = $true; SendMail = $true; SendTeamsMessage = $true; Backup = $true } }
    ) {
        $scopes = @(Get-MtGraphScope @Parameters)

        @($scopes | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }) | Should -BeNullOrEmpty
    }

    It 'Keeps EntitlementManagement.Read.All in sorted position between DirectoryRecommendations and IdentityRiskEvent' {
        $scopes = Get-MtGraphScope
        $directoryRecommendationsIndex = [array]::IndexOf($scopes, 'DirectoryRecommendations.Read.All')
        $entitlementManagementIndex = [array]::IndexOf($scopes, 'EntitlementManagement.Read.All')
        $identityRiskEventIndex = [array]::IndexOf($scopes, 'IdentityRiskEvent.Read.All')

        $directoryRecommendationsIndex | Should -BeLessThan $entitlementManagementIndex
        $entitlementManagementIndex | Should -BeLessThan $identityRiskEventIndex
    }

    It 'Includes the PIM v3 role management alert scope and excludes the deprecated PIM v2 scope' {
        $scopes = Get-MtGraphScope

        $scopes | Should -Contain 'RoleManagementAlert.Read.Directory'
        $scopes | Should -Not -Contain 'PrivilegedAccess.Read.AzureAD'
    }

    It 'Keeps RoleManagementAlert.Read.Directory in sorted position between RoleManagement and SecurityIdentitiesSensors' {
        $scopes = Get-MtGraphScope
        $roleManagementIndex = [array]::IndexOf($scopes, 'RoleManagement.Read.All')
        $roleManagementAlertIndex = [array]::IndexOf($scopes, 'RoleManagementAlert.Read.Directory')
        $securityIdentitiesSensorsIndex = [array]::IndexOf($scopes, 'SecurityIdentitiesSensors.Read.All')

        $roleManagementIndex | Should -BeLessThan $roleManagementAlertIndex
        $roleManagementAlertIndex | Should -BeLessThan $securityIdentitiesSensorsIndex
    }
    Context 'Backup' {
        BeforeAll {
            $script:defaultScopes = @(Get-MtGraphScope)
            $script:backupScopes = @(Get-MtGraphScope -Backup)
            $script:cataloguePermissions = @(Get-MtBackupCatalogue |
                    Where-Object { $_.enabled -eq $true -and $_.source.kind -eq 'graph' } |
                    ForEach-Object { $_.permissions } | Sort-Object -Unique)
        }

        It 'Includes every read permission of the enabled Graph types of the backup catalogue' {
            $script:cataloguePermissions.Count | Should -BeGreaterThan 0
            foreach ($permission in $script:cataloguePermissions) {
                $script:backupScopes | Should -Contain $permission
            }
        }

        It 'Includes the read permissions of the directory tier''s large data sets' {
            foreach ($permission in 'User.Read.All', 'Group.Read.All', 'Member.Read.Hidden', 'Application.Read.All', 'Device.Read.All', 'DelegatedPermissionGrant.Read.All') {
                $script:backupScopes | Should -Contain $permission
            }
        }

        It 'Keeps every default scope, in order, ahead of the backup permissions' {
            $script:backupScopes[0..($script:defaultScopes.Count - 1)] | Should -Be $script:defaultScopes
        }

        It 'Adds only read permissions' {
            @($script:backupScopes | Where-Object { $_ -match 'ReadWrite' }) | Should -BeNullOrEmpty
            $added = @($script:backupScopes | Where-Object { $_ -notin $script:defaultScopes })
            $added.Count | Should -BeGreaterThan 0
            @($added | Where-Object { $_ -notmatch '^[\w-]+\.Read(Basic)?(\.[\w-]+)*$' }) | Should -BeNullOrEmpty
        }

        It 'Adds no permission of a type that is not enabled or not read from Graph' {
            $others = @(Get-MtBackupCatalogue |
                    Where-Object { -not ($_.enabled -eq $true -and $_.source.kind -eq 'graph') } |
                    ForEach-Object { $_.permissions } | Sort-Object -Unique |
                    Where-Object { $_ -notin $script:cataloguePermissions -and $_ -notin $script:defaultScopes })
            foreach ($permission in $others) {
                $script:backupScopes | Should -Not -Contain $permission
            }
        }

        It 'Leaves out a ReadWrite permission even if the catalogue lists one' {
            Mock Get-MtBackupCatalogue -ModuleName Maester {
                [pscustomobject]@{ enabled = $true; source = [pscustomobject]@{ kind = 'graph' }; permissions = @('Fake.Read.All', 'Fake.ReadWrite.All') }
                [pscustomobject]@{ enabled = $false; source = [pscustomobject]@{ kind = 'graph' }; permissions = @('Disabled.Read.All') }
                [pscustomobject]@{ enabled = $true; source = [pscustomobject]@{ kind = 'cmdlet' }; permissions = @('Exchange.ManageAsApp') }
            }

            $scopes = @(Get-MtGraphScope -Backup)

            $scopes | Should -Contain 'Fake.Read.All'
            $scopes | Should -Not -Contain 'Fake.ReadWrite.All'
            $scopes | Should -Not -Contain 'Disabled.Read.All'
            $scopes | Should -Not -Contain 'Exchange.ManageAsApp'
        }

        It 'Leaves the default scopes unchanged without -Backup' {
            Mock Get-MtBackupCatalogue -ModuleName Maester { throw 'The catalogue is read only with -Backup.' }

            { Get-MtGraphScope } | Should -Not -Throw
            Should -Invoke Get-MtBackupCatalogue -ModuleName Maester -Times 0 -Exactly
            @(Get-MtGraphScope) | Should -Be $script:defaultScopes
        }
    }
}
