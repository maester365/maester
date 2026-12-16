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
        @{ Name = 'all switches'; Parameters = @{ IncludePreview = $true; Privileged = $true; SendMail = $true; SendTeamsMessage = $true } }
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
}
