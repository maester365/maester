Describe 'Test-MtPimAlertsExists' {
    BeforeAll {
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtPimAlertsExists
        function New-PimAlert {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper creates an in-memory fixture and has no external side effects.')]
            param(
                [string] $AlertId = 'RedundantAssignmentAlert',
                [bool] $IsActive = $true,
                [object[]] $AlertIncidents = @(),
                [object] $LastScannedDateTime = '2026-11-13T01:20:52Z'
            )

            return [PSCustomObject]@{
                id                  = "DirectoryRole_tenant-id_$AlertId"
                alertDefinitionId   = "DirectoryRole_tenant-id_$AlertId"
                isActive            = $IsActive
                incidentCount       = $AlertIncidents.Count
                lastScannedDateTime = $LastScannedDateTime
                alertDefinition     = [PSCustomObject]@{
                    displayName    = 'PIM alert name'
                    description    = 'PIM alert description'
                    securityImpact = 'PIM security impact'
                    mitigationSteps = 'PIM mitigation steps'
                    howToPrevent   = 'PIM prevention guidance'
                }
                alertConfiguration  = [PSCustomObject]@{
                    isEnabled = $true
                }
                alertIncidents      = $AlertIncidents
            }
        }

        function New-PimAlertIncident {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper creates an in-memory fixture and has no external side effects.')]
            param(
                [string] $AssigneeId,
                [string] $AssigneeDisplayName,
                [string] $AssigneeUserPrincipalName,
                [string] $RoleTemplateId = 'control-plane-role',
                [string] $RoleDisplayName = 'Global Administrator'
            )

            return [PSCustomObject]@{
                id                        = "assignment-$AssigneeId"
                assigneeId                = $AssigneeId
                assigneeDisplayName       = $AssigneeDisplayName
                assigneeUserPrincipalName = $AssigneeUserPrincipalName
                roleTemplateId            = $RoleTemplateId
                roleDisplayName           = $RoleDisplayName
            }
        }
    }

    BeforeEach {
        $script:testDescription = $null
        $script:testResult = $null
        $script:skippedBecause = $null
        $script:skippedCustomReason = $null

        Mock -ModuleName Maester Get-MgContext {
            return [PSCustomObject]@{ TenantId = 'tenant-id' }
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Description, $Result, $SkippedBecause, $SkippedCustomReason)

            $script:testDescription = $Description
            $script:testResult = $Result
            $script:skippedBecause = $SkippedBecause
            $script:skippedCustomReason = $SkippedCustomReason
        }
        Mock -ModuleName Maester Invoke-WebRequest
    }

    It 'queries the PIM v3 alert endpoint and preserves the existing result contract' {
        $incident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'User One' -AssigneeUserPrincipalName 'user1@contoso.com'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -AlertIncidents @($incident)
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Exactly 1 -ParameterFilter {
            $ApiVersion -eq 'beta' -and
            $RelativeUri -eq 'identityGovernance/roleManagementAlerts/alerts/DirectoryRole_tenant-id_RedundantAssignmentAlert?$expand=alertDefinition,alertConfiguration,alertIncidents'
        }
        $result.isActive | Should -BeTrue
        $result.numberOfAffectedItems | Should -Be 1
        $result.alertName | Should -Be 'PIM alert name'
        $result.alertDescription | Should -Be 'PIM alert description'
        $result.securityImpact | Should -Be 'PIM security impact'
        $result.mitigationSteps | Should -Be 'PIM mitigation steps'
        $result.howToPrevent | Should -Be 'PIM prevention guidance'
        $script:testDescription | Should -Match 'PIM security impact'
        $script:testResult | Should -Match 'User One with Global Administrator by AssigneeId user-1'
    }

    It 'returns zero affected items for an inactive alert' {
        $incident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'User One' -AssigneeUserPrincipalName 'user1@contoso.com'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -IsActive $false -AlertIncidents @($incident)
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        $result.numberOfAffectedItems | Should -Be 0
        $script:testResult | Should -Be 'Well done. No role assignment in scope is affected by the PIM alert **PIM alert name** (last scan: 2026-11-13 01:20 UTC).'
    }

    It 'skips an inactive alert that PIM has never scanned' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -IsActive $false -LastScannedDateTime '0001-01-01T00:00:00Z'
        }
        Mock -ModuleName Maester Get-MtEamClassification { @{ 'control-plane-role' = 'ControlPlane' } }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert -FilteredAccessLevel ControlPlane

        $result | Should -BeNullOrEmpty
        $script:skippedBecause | Should -Be 'Custom'
        $script:skippedCustomReason | Should -Match 'PIM has not scanned this alert'
        $script:testResult | Should -BeNullOrEmpty
        Should -Invoke Get-MtEamClassification -ModuleName Maester -Times 0 -Exactly
    }

    It 'skips an inactive alert whose scan date is the minimum DateTime value' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -IsActive $false -LastScannedDateTime ([datetime]::SpecifyKind([datetime]::MinValue, 'Utc'))
        }

        Test-MtPimAlertsExists -AlertId StaleSignInAlert | Should -BeNullOrEmpty
        $script:skippedBecause | Should -Be 'Custom'
    }

    It 'still evaluates an active alert whatever its scan date' {
        $incident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'User One' -AssigneeUserPrincipalName 'user1@contoso.com'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -AlertIncidents @($incident) -LastScannedDateTime '0001-01-01T00:00:00Z'
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        $result.numberOfAffectedItems | Should -Be 1
        $script:skippedBecause | Should -BeNullOrEmpty
    }

    It 'evaluates an inactive alert without a scan date as before' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -IsActive $false -LastScannedDateTime $null
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        $result.numberOfAffectedItems | Should -Be 0
        $script:skippedBecause | Should -BeNullOrEmpty
        $script:testResult | Should -Be 'Well done. No role assignment in scope is affected by the PIM alert **PIM alert name**.'
    }

    It 'filters incidents by Enterprise Access Model role classification' {
        $controlPlaneIncident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'Control User' -AssigneeUserPrincipalName 'control@contoso.com' -RoleTemplateId 'control-plane-role'
        $managementPlaneIncident = New-PimAlertIncident -AssigneeId 'user-2' -AssigneeDisplayName 'Management User' -AssigneeUserPrincipalName 'management@contoso.com' -RoleTemplateId 'management-plane-role'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -AlertIncidents @($controlPlaneIncident, $managementPlaneIncident)
        }
        Mock -ModuleName Maester Get-MtEamClassification {
            return @{
                'control-plane-role'    = 'ControlPlane'
                'management-plane-role' = 'ManagementPlane'
            }
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert -FilteredAccessLevel ControlPlane

        $result.numberOfAffectedItems | Should -Be 1
        $script:testResult | Should -Match 'Control User'
        $script:testResult | Should -Not -Match 'Management User'
        Should -Invoke Get-MtEamClassification -ModuleName Maester -Exactly 1
        Should -Invoke Invoke-WebRequest -ModuleName Maester -Times 0
    }

    It 'skips when a requested classification is unavailable' {
        $controlPlaneIncident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'Control User' -AssigneeUserPrincipalName 'control@contoso.com' -RoleTemplateId 'control-plane-role'
        $managementPlaneIncident = New-PimAlertIncident -AssigneeId 'user-2' -AssigneeDisplayName 'Management User' -AssigneeUserPrincipalName 'management@contoso.com' -RoleTemplateId 'management-plane-role'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return New-PimAlert -AlertIncidents @($controlPlaneIncident, $managementPlaneIncident)
        }
        Mock -ModuleName Maester Get-MtEamClassification { throw 'classification unavailable' }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert -FilteredAccessLevel ControlPlane

        $result | Should -BeNullOrEmpty
        $script:skippedBecause | Should -Be 'Error'
        Should -Invoke Invoke-WebRequest -ModuleName Maester -Times 0
    }

    It 'skips when a requested classification is empty' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { New-PimAlert }
        Mock -ModuleName Maester Get-MtEamClassification { @{} }
        Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert -FilteredAccessLevel ControlPlane | Should -BeNullOrEmpty
        $script:skippedBecause | Should -Be 'Error'
    }

    It 'applies changing pipeline tiers while loading classification once' {
        $incident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'Control User' -RoleTemplateId 'control-plane-role'
        $cachedAlert = New-PimAlert -AlertIncidents @($incident)
        Mock -ModuleName Maester Invoke-MtGraphRequest { $cachedAlert }
        Mock -ModuleName Maester Get-MtEamClassification { @{ 'control-plane-role' = 'ControlPlane'; 'management-plane-role' = 'ManagementPlane' } }
        # AlertId binds by value; tier binds by property on each string item.
        $control = 'RedundantAssignmentAlert' | Add-Member -NotePropertyName FilteredAccessLevel -NotePropertyValue 'ControlPlane' -PassThru
        $management = 'RedundantAssignmentAlert' | Add-Member -NotePropertyName FilteredAccessLevel -NotePropertyValue 'ManagementPlane' -PassThru
        $results = @($control, $management) | Test-MtPimAlertsExists
        $results.Count | Should -Be 2
        $results[0].numberOfAffectedItems | Should -Be 1
        $results[1].numberOfAffectedItems | Should -Be 0
        [object]::ReferenceEquals($results[0], $results[1]) | Should -BeFalse
        $cachedAlert.PSObject.Properties.Name | Should -Not -Contain 'numberOfAffectedItems'
        Should -Invoke Get-MtEamClassification -ModuleName Maester -Exactly 1
        Should -Invoke Invoke-WebRequest -ModuleName Maester -Exactly 0
    }

    It 'excludes every configured break-glass account and the members of configured groups' {
        $groupId = 'fa4efa4e-0000-0000-0000-000000000001'
        $incidents = foreach ($name in 'First', 'Second', 'Member', 'Regular') {
            New-PimAlertIncident -AssigneeId $name -AssigneeDisplayName "$name Admin"
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest { New-PimAlert -AlertIncidents $incidents }
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount {
            [PSCustomObject]@{ ObjectId = 'First'; Type = 'user' }
            [PSCustomObject]@{ ObjectId = 'Second'; Type = 'user' }
            [PSCustomObject]@{ ObjectId = $groupId; Type = 'group' }
        }
        Mock -ModuleName Maester Get-MtGroupMember { [PSCustomObject]@{ id = 'Member' } }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert -EmergencyAccessAccounts @{ Id = 'configured' }

        $result.numberOfAffectedItems | Should -Be 1
        $script:testResult | Should -Match 'Regular Admin'
        $script:testResult | Should -Not -Match 'First Admin|Second Admin|Member Admin'
        Should -Invoke Get-MtGroupMember -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $GroupId -eq $groupId -and $Recursive }
    }

    It 'excludes nobody when no break-glass accounts are configured' {
        $incident = New-PimAlertIncident -AssigneeId 'user-1' -AssigneeDisplayName 'User One'
        Mock -ModuleName Maester Invoke-MtGraphRequest { New-PimAlert -AlertIncidents @($incident) }
        Mock -ModuleName Maester Get-MtUser

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        $result.numberOfAffectedItems | Should -Be 1
        Should -Invoke Get-MtUser -ModuleName Maester -Times 0 -Exactly
    }

    It 'skips the test when the PIM v3 request fails' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            throw 'PIM v3 is unavailable'
        }

        $result = Test-MtPimAlertsExists -AlertId RedundantAssignmentAlert

        $result | Should -BeNullOrEmpty
        $script:skippedBecause | Should -Be 'Error'
    }
}
