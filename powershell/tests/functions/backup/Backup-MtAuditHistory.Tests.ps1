# Backup-MtAuditHistory and Get-MtBackupAuditHistory with Graph mocked: Entra directory audits and Intune audit events
# answered from fake events (fa4efa4e ids, contoso domains), written to a store in TestDrive.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:TenantId = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:PolicyId = 'fa4efa4e-0000-4000-8000-00000000ca01'
    $script:UserId = 'fa4efa4e-0000-4000-8000-000000000c01'

    $script:CaEvent = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000e0001'; activityDateTime = '2026-12-20T10:15:00Z'; loggedByService = 'Conditional Access'
        activityDisplayName = 'Update conditional access policy'; operationType = 'Update'; result = 'success'
        initiatedBy = [pscustomobject]@{ user = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; id = 'fa4efa4e-0000-4000-8000-000000000a01'; ipAddress = '203.0.113.7' } }
        targetResources = @([pscustomobject]@{
                id = $script:PolicyId; displayName = 'Require MFA'; type = 'Policy'
                modifiedProperties = @([pscustomobject]@{
                        displayName = 'ConditionalAccessPolicy'
                        oldValue = '{"id":"fa4efa4e-0000-4000-8000-00000000ca01","displayName":"Require MFA","state":"enabledForReportingButNotEnforced","modifiedDateTime":"2026-12-01T00:00:00.1200000Z"}'
                        newValue = '{"id":"fa4efa4e-0000-4000-8000-00000000ca01","displayName":"Require MFA","state":"enabled","modifiedDateTime":"2026-12-20T10:15:00.1200000Z"}'
                    })
            })
    }
    $script:NoiseEvent = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000e0002'; activityDateTime = '2026-12-20T11:00:00Z'; loggedByService = 'Conditional Access'
        activityDisplayName = 'Something unrelated'; operationType = 'Other'; result = 'success'
        initiatedBy = [pscustomobject]@{ app = [pscustomobject]@{ displayName = 'Some app'; servicePrincipalId = 'fa4efa4e-0000-4000-8000-000000000b01' } }
        targetResources = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000b02'; type = 'Other' })
    }
    $script:UserEvent = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000e0003'; activityDateTime = '2026-12-21T09:00:00Z'; loggedByService = 'Core Directory'
        activityDisplayName = 'Update user'; operationType = 'Update'; result = 'success'
        initiatedBy = [pscustomobject]@{ app = [pscustomobject]@{ displayName = 'Sync app'; servicePrincipalId = 'fa4efa4e-0000-4000-8000-000000000b01' } }
        targetResources = @([pscustomobject]@{
                id = $script:UserId; displayName = $null; userPrincipalName = 'adele@contoso.com'; type = 'User'
                modifiedProperties = @(
                    [pscustomobject]@{ displayName = 'JobTitle'; oldValue = '["Engineer"]'; newValue = '["Manager"]' }
                    [pscustomobject]@{ displayName = 'Included Updated Properties'; oldValue = $null; newValue = '"JobTitle"' }
                )
            })
    }
    $script:CompliancePatch = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000f0001'; activityDateTime = '2026-06-01T08:00:00Z'; activity = 'Patch DeviceCompliancePolicy'
        activityType = 'Patch DeviceCompliancePolicy'; activityOperationType = 'Patch'; activityResult = 'Success'
        actor = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; userId = 'fa4efa4e-0000-4000-8000-000000000a01'; ipAddress = '203.0.113.7' }
        resources = @([pscustomobject]@{
                resourceId = 'fa4efa4e-0000-4000-8000-00000000c001'; displayName = 'Windows compliance'; auditResourceType = 'Windows10CompliancePolicy'
                modifiedProperties = @(
                    [pscustomobject]@{ displayName = 'PasswordRequired'; oldValue = 'False'; newValue = 'True' }
                    [pscustomobject]@{ displayName = '$Collection.RoleScopeTagIds[0]'; oldValue = ''; newValue = '0' }
                    [pscustomobject]@{ displayName = 'DeviceManagementAPIVersion'; oldValue = ''; newValue = '5023-05-01' }
                )
            })
    }
    $script:SettingsCatalogPatch = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000f0002'; activityDateTime = '2026-06-02T08:00:00Z'; activity = 'Patch DeviceManagementConfigurationPolicy'
        activityType = 'Patch DeviceManagementConfigurationPolicy'; activityOperationType = 'Patch'; activityResult = 'Success'
        actor = [pscustomobject]@{ applicationDisplayName = 'Microsoft Intune portal extension'; applicationId = 'fa4efa4e-0000-4000-8000-000000000b03' }
        resources = @([pscustomobject]@{
                resourceId = 'fa4efa4e-0000-4000-8000-00000000c002'; displayName = 'Edge baseline'; auditResourceType = 'DeviceManagementConfigurationPolicy'
                modifiedProperties = @([pscustomobject]@{ displayName = 'Name'; oldValue = 'Edge baseline'; newValue = 'Edge baseline' })
            })
    }
    $script:AssignmentEvent = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000f0003'; activityDateTime = '2026-06-03T08:00:00Z'; activity = 'Assign DeviceConfiguration'
        activityType = 'Create DeviceConfigurationAssignment'; activityOperationType = 'Create'; activityResult = 'Success'
        actor = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; userId = 'fa4efa4e-0000-4000-8000-000000000a01' }
        resources = @([pscustomobject]@{
                resourceId = 'fa4efa4e-0000-4000-8000-00000000c003_fa4efa4e-0000-4000-8000-00000000a002'; displayName = ''; auditResourceType = 'DeviceConfigurationAssignment'
                modifiedProperties = @([pscustomobject]@{ displayName = 'Target.GroupId'; oldValue = ''; newValue = 'fa4efa4e-0000-4000-8000-00000000a002' })
            })
    }
    $script:GetEvent = [pscustomobject]@{
        id = 'fa4efa4e-0000-4000-8000-0000000f0004'; activityDateTime = '2026-06-04T08:00:00Z'; activity = 'Get DeviceCompliancePolicy'
        activityType = 'Get DeviceCompliancePolicy'; activityOperationType = 'Get'; activityResult = 'Success'
        actor = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com' }
        resources = @([pscustomobject]@{ resourceId = 'fa4efa4e-0000-4000-8000-00000000c001'; auditResourceType = 'Windows10CompliancePolicy' })
    }
}

Describe 'Backup-MtAuditHistory' {
    BeforeEach {
        $script:Store = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:GraphCalls = [System.Collections.Generic.List[object]]::new()
        $script:EntraEvents = @($script:CaEvent, $script:NoiseEvent)
        $script:KeyObjectEvents = @($script:UserEvent)
        $script:IntuneEvents = @($script:CompliancePatch, $script:SettingsCatalogPatch, $script:AssignmentEvent, $script:GetEvent)
        $script:IntuneError = $null

        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Write-Warning { }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'FA4EFA4E-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
            $lock
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $script:GraphCalls.Add([pscustomobject]@{ Uri = $RelativeUri; ApiVersion = $ApiVersion; Filter = $Filter })
            if ($RelativeUri -eq 'deviceManagement/auditEvents') {
                if ($script:IntuneError) { throw $script:IntuneError }
                return $script:IntuneEvents
            }
            if ($Filter -like 'targetResources/any*') { return $script:KeyObjectEvents }
            if ($Filter -like "loggedByService eq 'Conditional Access'*") { return $script:EntraEvents }
            return @()
        }
    }

    It 'writes a full change for a Conditional Access event, with the policy before and after as Graph JSON' {
        $summary = Backup-MtAuditHistory -Path $script:Store -Confirm:$false
        $summary.TenantId | Should -Be $script:TenantId
        ($summary.Sources | Where-Object Source -EQ 'entra').Status | Should -Be 'complete'

        $change = Get-MtBackupAuditHistory -Path $script:Store -Type entra/conditional-access-policy
        @($change).Count | Should -Be 1
        $change.kind | Should -Be 'full'
        $change.key | Should -Be $script:PolicyId
        $change.actor.upn | Should -Be 'admin@contoso.com'
        $change.at | Should -Be '2026-12-20T10:15:00.000Z'
        # Dates in the body stay as Graph wrote them.
        $line = Get-Content (Get-ChildItem (Join-Path $script:Store "audit/$script:TenantId") -Filter '2026-12.jsonl').FullName | Where-Object { $_ -like '*conditional-access-policy*' }
        $line | Should -BeLike '*"modifiedDateTime":"2026-12-20T10:15:00.1200000Z"*'
        $change.before.state | Should -Be 'enabledForReportingButNotEnforced'
        $change.after.state | Should -Be 'enabled'
    }

    It 'ignores events of a service that no rule maps' {
        Backup-MtAuditHistory -Path $script:Store -Source entra -Confirm:$false | Out-Null
        @(Get-MtBackupAuditHistory -Path $script:Store | Where-Object { $_.eventId -eq $script:NoiseEvent.id }).Count | Should -Be 0
    }

    It 'reads key objects by target id and keeps their property changes' {
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId.ToUpperInvariant() -Confirm:$false | Out-Null
        $keyCall = @($script:GraphCalls | Where-Object { $_.Filter -like 'targetResources/any*' })
        $keyCall.Count | Should -Be 1
        $keyCall[0].Filter | Should -BeLike "targetResources/any(t:t/id eq '$script:UserId') and activityDateTime ge *"
        $change = Get-MtBackupAuditHistory -Path $script:Store -Key $script:UserId
        $change.type | Should -Be 'entra/user'
        $change.kind | Should -Be 'properties'
        @($change.properties).Count | Should -Be 1
        $change.properties[0].path | Should -Be '$.jobTitle'
        $change.properties[0].new | Should -Be 'Manager'
        $change.actor.app | Should -Be 'Sync app'
    }

    It 'keeps an event about two key objects for each of them' {
        $groupId = 'fa4efa4e-0000-4000-8000-00000000a001'
        $script:KeyObjectEvents = @([pscustomobject]@{
                id = 'fa4efa4e-0000-4000-8000-0000000e0004'; activityDateTime = '2026-12-22T09:00:00Z'; loggedByService = 'Core Directory'
                activityDisplayName = 'Add member to group'; operationType = 'Assign'; result = 'success'
                initiatedBy = [pscustomobject]@{ user = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; id = 'fa4efa4e-0000-4000-8000-000000000a01' } }
                targetResources = @(
                    [pscustomobject]@{ id = $groupId; displayName = 'Admins'; type = 'Group'; modifiedProperties = @() }
                    [pscustomobject]@{ id = $script:UserId; userPrincipalName = 'adele@contoso.com'; type = 'User'; modifiedProperties = @() }
                )
            })
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $groupId, $script:UserId -Confirm:$false | Out-Null
        (Get-MtBackupAuditHistory -Path $script:Store -Key $groupId).type | Should -Be 'entra/group'
        (Get-MtBackupAuditHistory -Path $script:Store -Key $script:UserId).type | Should -Be 'entra/user'
    }

    It 'reads a key object or a type no earlier run read from the start of the retention' {
        Backup-MtAuditHistory -Path $script:Store -Source entra -Type entra/conditional-access-policy -Confirm:$false | Out-Null
        $script:GraphCalls.Clear()
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId -Confirm:$false | Out-Null
        foreach ($call in $script:GraphCalls) {
            $since = [datetime]::Parse(($call.Filter -split 'activityDateTime ge ')[1].Split(' ')[0], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
            ([datetime]::UtcNow - $since).TotalDays | Should -BeGreaterThan 29 -Because $call.Filter
        }
        $script:GraphCalls.Clear()
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId -Confirm:$false | Out-Null
        foreach ($call in $script:GraphCalls) {
            $since = [datetime]::Parse(($call.Filter -split 'activityDateTime ge ')[1].Split(' ')[0], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
            ([datetime]::UtcNow - $since).TotalMinutes | Should -BeLessThan 20 -Because $call.Filter
        }
    }

    It 'records a key object as followed only after an Entra read of it' {
        Backup-MtAuditHistory -Path $script:Store -Source entra -Confirm:$false | Out-Null
        Backup-MtAuditHistory -Path $script:Store -Source intune -KeyObject $script:UserId -Confirm:$false | Out-Null
        $script:GraphCalls.Clear()
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId -Confirm:$false | Out-Null
        $keyCall = @($script:GraphCalls | Where-Object { $_.Filter -like 'targetResources/any*' })[0]
        $since = [datetime]::Parse(($keyCall.Filter -split 'activityDateTime ge ')[1].Split(' ')[0], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        ([datetime]::UtcNow - $since).TotalDays | Should -BeGreaterThan 29 -Because $keyCall.Filter
    }

    It 'keeps the event of a key object when the same event names a policy a rule maps' {
        $script:KeyObjectEvents = @([pscustomobject]@{
                id = 'fa4efa4e-0000-4000-8000-0000000e0005'; activityDateTime = '2026-12-22T10:00:00Z'; loggedByService = 'Conditional Access'
                activityDisplayName = 'Update conditional access policy'; operationType = 'Update'; result = 'success'
                initiatedBy = [pscustomobject]@{ user = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; id = 'fa4efa4e-0000-4000-8000-000000000a01' } }
                targetResources = @(
                    [pscustomobject]@{ id = $script:PolicyId; displayName = 'Require MFA'; type = 'Policy'; modifiedProperties = @() }
                    [pscustomobject]@{ id = $script:UserId; userPrincipalName = 'adele@contoso.com'; type = 'User'; modifiedProperties = @() }
                )
            })
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId -Confirm:$false | Out-Null
        $change = Get-MtBackupAuditHistory -Path $script:Store -Key $script:UserId
        $change.type | Should -Be 'entra/user'
        $change.eventId | Should -Be 'fa4efa4e-0000-4000-8000-0000000e0005'
    }

    It 'keeps strings that look like dates as the text the audit log gave, in nested values too' {
        $script:KeyObjectEvents = @([pscustomobject]@{
                id = 'fa4efa4e-0000-4000-8000-0000000e0006'; activityDateTime = '2026-12-23T09:00:00Z'; loggedByService = 'Core Directory'
                activityDisplayName = 'Update user'; operationType = 'Update'; result = 'success'
                initiatedBy = [pscustomobject]@{ app = [pscustomobject]@{ displayName = 'Sync app'; servicePrincipalId = 'fa4efa4e-0000-4000-8000-000000000b01' } }
                targetResources = @([pscustomobject]@{
                        id = $script:UserId; userPrincipalName = 'adele@contoso.com'; type = 'User'
                        modifiedProperties = @([pscustomobject]@{
                                displayName = 'StsRefreshTokensValidFrom'; oldValue = '[{"at":{"startDateTime":"2026-01-02T03:04:05.1200000+02:00"}}]'
                                newValue = '"2026-01-02T03:04:05.1200000+02:00"'
                            })
                    })
            })
        Backup-MtAuditHistory -Path $script:Store -Source entra -KeyObject $script:UserId -Confirm:$false | Out-Null
        $change = Get-MtBackupAuditHistory -Path $script:Store -Key $script:UserId
        $change.properties[0].new | Should -BeOfType [string]
        $change.properties[0].new | Should -Be '2026-01-02T03:04:05.1200000+02:00'
        $change.properties[0].old[0].at.startDateTime | Should -BeOfType [string]
        $change.properties[0].old[0].at.startDateTime | Should -Be '2026-01-02T03:04:05.1200000+02:00'
    }

    It 'appends after a line a cut-off run left unfinished' {
        $folder = Join-Path $script:Store "audit/$script:TenantId"
        $null = New-Item -ItemType Directory -Path $folder -Force
        [System.IO.File]::WriteAllText((Join-Path $folder '2026-12.jsonl'), '{"id":"entra:cut')
        Backup-MtAuditHistory -Path $script:Store -Source entra -Confirm:$false -WarningAction SilentlyContinue | Out-Null
        @(Get-MtBackupAuditHistory -Path $script:Store -Type entra/conditional-access-policy -WarningAction SilentlyContinue).Count | Should -Be 1
    }

    It 'rejects a key object that is not an object id' {
        { Backup-MtAuditHistory -Path $script:Store -KeyObject 'adele@contoso.com' -Confirm:$false } | Should -Throw '*is not an object id*'
    }

    It 'rejects a type the audit history does not map' {
        { Backup-MtAuditHistory -Path $script:Store -Type entra/not-a-type -Confirm:$false } | Should -Throw '*does not map the type*'
    }

    It 'turns Intune events into property, whoOnly and assignment changes and skips reads' {
        Backup-MtAuditHistory -Path $script:Store -Source intune -Confirm:$false | Out-Null
        $changes = @(Get-MtBackupAuditHistory -Path $script:Store)
        $changes.Count | Should -Be 3

        $compliance = $changes | Where-Object eventId -EQ $script:CompliancePatch.id
        $compliance.type | Should -Be 'intune/device-compliance-policy'
        $compliance.kind | Should -Be 'properties'
        @($compliance.properties.path) | Should -Be @('$.passwordRequired', '$.roleScopeTagIds')
        # Intune writes booleans as True and False; they are stored as booleans. Ids stay text.
        $compliance.properties[0].old | Should -BeExactly $false
        $compliance.properties[0].new | Should -BeExactly $true
        $compliance.properties[1].new | Should -BeExactly '0'

        $catalog = $changes | Where-Object eventId -EQ $script:SettingsCatalogPatch.id
        $catalog.type | Should -Be 'intune/configuration-policy'
        $catalog.kind | Should -Be 'whoOnly'
        $catalog.actor.app | Should -Be 'Microsoft Intune portal extension'

        $assignment = $changes | Where-Object eventId -EQ $script:AssignmentEvent.id
        $assignment.type | Should -Be 'intune/device-configuration'
        $assignment.key | Should -Be 'fa4efa4e-0000-4000-8000-00000000c003'
        $assignment.properties[0].name | Should -Be 'Assignment.Target.GroupId'
        $assignment.properties[0].path | Should -Be '$.assignments'
    }

    It 'reads the whole retention the first time, then from the last read, and writes each event once' {
        $first = Backup-MtAuditHistory -Path $script:Store -Confirm:$false
        $first.Changes | Should -Be 4
        $firstWindow = ($script:GraphCalls | Where-Object Uri -EQ 'deviceManagement/auditEvents')[0].Filter
        $since = [datetime]::Parse(($firstWindow -split ' ')[2], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        ([datetime]::UtcNow - $since).TotalDays | Should -BeGreaterThan 700

        $script:GraphCalls.Clear()
        $second = Backup-MtAuditHistory -Path $script:Store -Confirm:$false
        $second.Changes | Should -Be 0
        $window = ($script:GraphCalls | Where-Object Uri -EQ 'deviceManagement/auditEvents')[0].Filter
        $since = [datetime]::Parse(($window -split ' ')[2], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        ([datetime]::UtcNow - $since).TotalMinutes | Should -BeLessThan 20
        @(Get-MtBackupAuditHistory -Path $script:Store).Count | Should -Be 4

        $script:GraphCalls.Clear()
        Backup-MtAuditHistory -Path $script:Store -Backfill -Confirm:$false | Out-Null
        $window = ($script:GraphCalls | Where-Object Uri -EQ 'deviceManagement/auditEvents')[0].Filter
        $since = [datetime]::Parse(($window -split ' ')[2], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        ([datetime]::UtcNow - $since).TotalDays | Should -BeGreaterThan 700
    }

    It 'redacts the values of properties a backup redacts' {
        $script:IntuneEvents = @([pscustomobject]@{
                id = 'fa4efa4e-0000-4000-8000-0000000f0005'; activityDateTime = '2026-06-05T08:00:00Z'; activity = 'Patch DeviceConfiguration'
                activityType = 'Patch DeviceConfiguration'; activityOperationType = 'Patch'; activityResult = 'Success'
                actor = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com'; userId = 'fa4efa4e-0000-4000-8000-000000000a01' }
                resources = @([pscustomobject]@{
                        resourceId = 'fa4efa4e-0000-4000-8000-00000000c004'; displayName = 'Wi-Fi'; auditResourceType = 'DeviceConfiguration'
                        modifiedProperties = @(
                            [pscustomobject]@{ displayName = 'PreSharedKey'; oldValue = 'old-secret'; newValue = 'new-secret' }
                            [pscustomobject]@{ displayName = 'Ssid'; oldValue = 'Office'; newValue = 'Office-2' }
                            [pscustomobject]@{ displayName = 'ProxySettings'; oldValue = ''; newValue = '{"server":"proxy.contoso.com","password":"nested-secret"}' }
                        )
                    })
            })
        Backup-MtAuditHistory -Path $script:Store -Source intune -Confirm:$false | Out-Null
        $change = Get-MtBackupAuditHistory -Path $script:Store -Type intune/device-configuration
        ($change.properties | Where-Object path -EQ '$.preSharedKey').new | Should -Be '[redacted]'
        ($change.properties | Where-Object path -EQ '$.preSharedKey').old | Should -Be '[redacted]'
        ($change.properties | Where-Object path -EQ '$.ssid').new | Should -Be 'Office-2'
        ($change.properties | Where-Object path -EQ '$.proxySettings').new.server | Should -Be 'proxy.contoso.com'
        ($change.properties | Where-Object path -EQ '$.proxySettings').new.password | Should -Be '[redacted]'
        $from = [datetime]::new(2026, 6, 5, 8, 0, 0, [System.DateTimeKind]::Utc).AddTicks(1)
        Get-MtBackupAuditHistory -Path $script:Store -Type intune/device-configuration -From $from | Should -BeNullOrEmpty
        Get-MtBackupAuditHistory -Path $script:Store -Type intune/device-configuration -To $from | Should -Not -BeNullOrEmpty
        $text = Get-Content (Join-Path $script:Store "audit/$script:TenantId/2026-06.jsonl") -Raw
        $text | Should -Not -BeLike '*secret*'
    }

    It 'records a source it may not read and reads it from the start next time' {
        $body = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges.' } } | ConvertTo-Json -Compress
        $script:IntuneError = & (Get-Module Maester) { param($b) New-MtGraphFixtureError -Status 403 -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/deviceManagement/auditEvents' } $body
        $summary = Backup-MtAuditHistory -Path $script:Store -Confirm:$false
        $intune = $summary.Sources | Where-Object Source -EQ 'intune'
        $intune.Status | Should -Not -Be 'complete'
        Should -Invoke -ModuleName Maester Write-Warning -ParameterFilter { $Message -like '*intune audit log could not be read*' }
        ($summary.Sources | Where-Object Source -EQ 'entra').Status | Should -Be 'complete'
        $state = Get-Content (Join-Path $script:Store "audit/$script:TenantId/state.json") -Raw | ConvertFrom-Json
        $state.sources.intune.readTo | Should -BeNullOrEmpty

        $script:IntuneError = $null
        $script:GraphCalls.Clear()
        Backup-MtAuditHistory -Path $script:Store -Source intune -Confirm:$false | Out-Null
        $window = ($script:GraphCalls | Where-Object Uri -EQ 'deviceManagement/auditEvents')[0].Filter
        $since = [datetime]::Parse(($window -split ' ')[2], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        ([datetime]::UtcNow - $since).TotalDays | Should -BeGreaterThan 700
    }

    It 'stores a tenant setting under the empty key and keeps the id the audit log names' {
        $script:IntuneEvents = @([pscustomobject]@{
                id = 'fa4efa4e-0000-4000-8000-0000000f0005'; activityDateTime = '2026-06-05T08:00:00Z'; activity = 'Patch DeviceManagementSettings'
                activityType = 'Patch DeviceManagementSettings'; activityOperationType = 'Patch'; activityResult = 'Success'
                actor = [pscustomobject]@{ userPrincipalName = 'admin@contoso.com' }
                resources = @([pscustomobject]@{ resourceId = $script:TenantId; displayName = ''; auditResourceType = 'DeviceManagementSettings'; modifiedProperties = @() })
            })
        Backup-MtAuditHistory -Path $script:Store -Source intune -Confirm:$false | Out-Null
        $change = Get-MtBackupAuditHistory -Path $script:Store
        $change.type | Should -Be 'intune/device-management-settings'
        $change.key | Should -Be ''
        $change.objectId | Should -Be $script:TenantId
        @(Get-MtBackupAuditHistory -Path $script:Store -Key '').Count | Should -Be 1
        @(Get-MtBackupAuditHistory -Path $script:Store -Key 'other').Count | Should -Be 0
    }

    It 'does nothing with -WhatIf' {
        Backup-MtAuditHistory -Path $script:Store -WhatIf | Should -BeNullOrEmpty
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0
        Test-Path $script:Store | Should -BeFalse
    }
}

Describe 'Get-MtBackupAuditHistory' {
    It 'lists the types the audit history maps' {
        $types = Get-MtBackupAuditHistory -ListTypes
        $types | Should -Contain 'entra/conditional-access-policy'
        $types | Should -Contain 'entra/named-location-policy'
        $types | Should -Contain 'intune/device-compliance-policy'
        $types | Should -Contain 'intune/configuration-policy'
        Get-MtBackupAuditHistory -ListTypes | Should -Contain 'entra/user'
    }

    It 'maps only types the backup catalogue knows' {
        $catalogue = @(Get-MtBackupCatalogue | ForEach-Object { [string]$_.type })
        foreach ($type in Get-MtBackupAuditHistory -ListTypes) { $catalogue | Should -Contain $type }
    }

    It 'returns nothing for a store with no audit history' {
        $empty = Join-Path $TestDrive 'empty'
        $null = New-Item -ItemType Directory -Path (Join-Path $empty "audit/fa4efa4e-0000-4000-8000-000000000000") -Force
        @(Get-MtBackupAuditHistory -Path $empty).Count | Should -Be 0
    }
}
