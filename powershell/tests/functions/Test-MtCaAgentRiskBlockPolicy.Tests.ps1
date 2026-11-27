Describe 'Test-MtCaAgentRiskBlockPolicy' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCaAgentRiskBlockPolicy
        Mock -ModuleName Maester Add-MtTestResultDetail { }

        function New-AgentRiskPolicy {
            param(
                [string[]] $Agents = @('All'),
                [string[]] $Apps = @('All'),
                [string] $State = 'enabled',
                [string[]] $RiskLevels = @('high'),
                [string[]] $Controls = @('block')
            )
            [ordered]@{
                id            = [guid]::NewGuid().ToString()
                displayName   = 'Block high agent risk'
                state         = $State
                conditions    = [ordered]@{
                    agentIdRiskLevels  = $RiskLevels
                    applications       = [ordered]@{ includeApplications = $Apps }
                    clientApplications = [ordered]@{ includeAgentIdServicePrincipals = $Agents }
                }
                grantControls = [ordered]@{ operator = 'OR'; builtInControls = $Controls }
            } | ConvertTo-Json -Depth 6 | ConvertFrom-Json
        }
    }

    It 'passes for all agent identities and all resources' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { New-AgentRiskPolicy }

        Test-MtCaAgentRiskBlockPolicy | Should -BeTrue
    }

    It 'ignores a report-only policy' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { New-AgentRiskPolicy -State 'enabledForReportingButNotEnforced' }

        Test-MtCaAgentRiskBlockPolicy | Should -BeFalse
    }

    It 'fails for a policy scoped to <Case>' -ForEach @(
        @{ Case = 'one agent identity'; Agents = @('aaaaaaaa-0000-0000-0000-000000000001'); Apps = @('All') }
        @{ Case = 'one resource'; Agents = @('All'); Apps = @('00000003-0000-0000-c000-000000000000') }
        @{ Case = 'no agent identity'; Agents = @(); Apps = @('All') }
    ) {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { New-AgentRiskPolicy -Agents $Agents -Apps $Apps }

        Test-MtCaAgentRiskBlockPolicy | Should -BeFalse
    }

    It 'fails when the policy has <Case>' -ForEach @(
        @{ Case = 'an excluded agent identity'; Section = 'clientApplications'; Property = 'excludeAgentIdServicePrincipals'; Value = @('aaaaaaaa-0000-0000-0000-000000000001') }
        @{ Case = 'an agent filter'; Section = 'clientApplications'; Property = 'agentIdServicePrincipalFilter'; Value = @{ mode = 'include'; rule = 'CustomSecurityAttribute.Team -eq "Pilot"' } }
        @{ Case = 'an excluded resource'; Section = 'applications'; Property = 'excludeApplications'; Value = @('00000003-0000-0000-c000-000000000000') }
        @{ Case = 'a resource filter'; Section = 'applications'; Property = 'applicationFilter'; Value = @{ mode = 'include'; rule = 'CustomSecurityAttribute.Tier -eq "Low"' } }
    ) {
        $script:Narrowing = @{ Section = $Section; Property = $Property; Value = $Value }
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            $policy = New-AgentRiskPolicy
            $policy.conditions.($script:Narrowing.Section) | Add-Member -NotePropertyName $script:Narrowing.Property -NotePropertyValue $script:Narrowing.Value
            $policy
        }

        Test-MtCaAgentRiskBlockPolicy | Should -BeFalse
    }

    It 'passes when the exclusion lists are present but empty' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            $policy = New-AgentRiskPolicy
            $policy.conditions.clientApplications | Add-Member -NotePropertyName excludeAgentIdServicePrincipals -NotePropertyValue @()
            $policy.conditions.clientApplications | Add-Member -NotePropertyName agentIdServicePrincipalFilter -NotePropertyValue $null
            $policy.conditions.applications | Add-Member -NotePropertyName excludeApplications -NotePropertyValue @()
            $policy.conditions.applications | Add-Member -NotePropertyName applicationFilter -NotePropertyValue $null
            $policy
        }

        Test-MtCaAgentRiskBlockPolicy | Should -BeTrue
    }

    It 'fails without the high risk level or the block control' -ForEach @(
        @{ RiskLevels = @('medium'); Controls = @('block') }
        @{ RiskLevels = @('high'); Controls = @('mfa') }
    ) {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { New-AgentRiskPolicy -RiskLevels $RiskLevels -Controls $Controls }

        Test-MtCaAgentRiskBlockPolicy | Should -BeFalse
    }

    It 'passes when a narrow policy sits next to a full one, and lists only the full one' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            New-AgentRiskPolicy -Agents @('aaaaaaaa-0000-0000-0000-000000000001')
            New-AgentRiskPolicy
        }

        Test-MtCaAgentRiskBlockPolicy | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            @($GraphObjects).Count -eq 1 -and 'All' -in @($GraphObjects[0].conditions.clientApplications.includeAgentIdServicePrincipals)
        }
    }
}
