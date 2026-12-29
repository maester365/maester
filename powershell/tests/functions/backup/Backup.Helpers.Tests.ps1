# The backup helpers that do not touch the engine: the JSON copy and the error classification.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'ConvertTo-MtBackupNode' {
    It 'keeps every value as Graph wrote it and leaves out the top-level @odata.context annotations' {
        InModuleScope Maester {
            $source = '{"@odata.context":"x","@odata.type":"#t","id":"1","rules@odata.context":"z","when":"2026-01-02T03:04:05Z","part":"2026-01-01T00:00:00.1200000Z","local":"2026-01-02T03:04:05","offset":"2026-01-02T05:04:05+02:00","name":"Café","displayName":"2026-01-01","n":1.50,"big":12345678901234567890,"b":false,"list":[{"@odata.context":"y"}],"empty":[],"nothing":null}'
            $json = ConvertTo-MtBackupJson -InputObject (ConvertTo-MtBackupNode -Json $source -RemoveAnnotation)
            $json | Should -BeExactly '{"@odata.type":"#t","id":"1","when":"2026-01-02T03:04:05Z","part":"2026-01-01T00:00:00.1200000Z","local":"2026-01-02T03:04:05","offset":"2026-01-02T05:04:05+02:00","name":"Café","displayName":"2026-01-01","n":1.50,"big":12345678901234567890,"b":false,"list":[{"@odata.context":"y"}],"empty":[],"nothing":null}'
        }
    }

    It 'keeps the annotations without -RemoveAnnotation' {
        InModuleScope Maester {
            $node = ConvertTo-MtBackupNode -Json '{"@odata.context":"x","id":"1"}'
            $node -is [System.Text.Json.Nodes.JsonObject] | Should -BeTrue
            ConvertTo-MtBackupJson -InputObject $node | Should -BeExactly '{"@odata.context":"x","id":"1"}'
        }
    }

    It 'gives a new node on every call, so a change never reaches the text it was read from' {
        InModuleScope Maester {
            $text = '{"id":"1"}'
            $first = ConvertTo-MtBackupNode -Json $text
            $first['extra'] = 'x'
            ConvertTo-MtBackupJson -InputObject (ConvertTo-MtBackupNode -Json $text) | Should -BeExactly '{"id":"1"}'
        }
    }
}

Describe 'Get-MtBackupGraphError' {
    It 'reads the status, the Graph error code and the gap reason of <Name>' -ForEach @(
        @{ Name = 'a 403'; Status = 403; Code = 'Authorization_RequestDenied'; Message = 'Insufficient privileges.'; Reason = 'forbidden' }
        @{ Name = 'a 401'; Status = 401; Code = 'InvalidAuthenticationToken'; Message = 'Expired.'; Reason = 'forbidden' }
        @{ Name = 'a missing licence'; Status = 403; Code = 'Forbidden'; Message = 'The tenant does not have a valid license for this feature.'; Reason = 'notLicensed' }
        @{ Name = 'a service that is not set up'; Status = 400; Code = 'BadRequest'; Message = 'Request not applicable to target tenant.'; Reason = 'notLicensed' }
        @{ Name = 'a 404'; Status = 404; Code = 'ResourceNotFound'; Message = 'Resource not found.'; Reason = 'failed' }
    ) {
        $body = @{ error = @{ code = $Code; message = $Message } } | ConvertTo-Json -Compress
        $info = InModuleScope Maester -Parameters @{ Status = $Status; Body = $body } {
            Get-MtBackupGraphError -ErrorRecord (New-MtGraphFixtureError -Status $Status -Body $Body -Method GET -Uri 'https://graph.microsoft.com/beta/x')
        }
        $info.Status | Should -Be $Status
        $info.Code | Should -Be $Code
        $info.Reason | Should -Be $Reason
        $info.Detail | Should -Match "^$Status $Code"
    }

    It 'reads a failed request of a batch' {
        InModuleScope Maester {
            $record = [System.Management.Automation.ErrorRecord]::new([System.InvalidOperationException]::new("Graph batch request for 'x' failed with status 403 (Authorization_RequestDenied): Insufficient privileges."), 'MtGraphBatchRequestFailed', 'PermissionDenied', 'x')
            $info = Get-MtBackupGraphError -ErrorRecord $record
            $info.Status | Should -Be 403
            $info.Code | Should -Be 'Authorization_RequestDenied'
            $info.Reason | Should -Be 'forbidden'
        }
    }
}

Describe 'Test-MtBackupIgnoredError' {
    It 'matches the status, the code or text of the message, ignoring case' {
        InModuleScope Maester {
            $info = [pscustomobject]@{ Status = 404; Code = 'ResourceNotFound'; Text = 'The policy is Not Configured.' }
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError '404' | Should -BeTrue
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError 'resourcenotfound' | Should -BeTrue
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError 'not configured' | Should -BeTrue
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError '403', 'Forbidden' | Should -BeFalse
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError @() | Should -BeFalse
        }
    }

    It 'matches a status and code entry only when both match' {
        InModuleScope Maester {
            $info = [pscustomobject]@{ Status = 404; Code = 'NotFound'; Text = 'Tenant TLS Tenant Settings does not exist.' }
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError '404 NotFound' | Should -BeTrue
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError '404 notfound' | Should -BeTrue
            Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError '403 NotFound' | Should -BeFalse
            $other = [pscustomobject]@{ Status = 404; Code = 'UnknownError'; Text = 'NotFound somewhere in the text.' }
            Test-MtBackupIgnoredError -ErrorInfo $other -IgnoreError '404 NotFound' | Should -BeFalse
            $noCode = [pscustomobject]@{ Status = 404; Code = $null; Text = '404 NotFound' }
            Test-MtBackupIgnoredError -ErrorInfo $noCode -IgnoreError '404 NotFound' | Should -BeFalse
        }
    }
}

Describe 'Read-MtBackupType' {
    It 'sends $count=true with an advanced query (ConsistencyLevel: eventual) and stores the expanded navigation without its annotation' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest {
                '{"@odata.context":"ctx","id":"fa4efa4e-0000-4000-8000-0000000000a1","displayName":"App with a federated credential","federatedIdentityCredentials@odata.context":"ctx","federatedIdentityCredentials":[{"id":"fa4efa4e-0000-4000-8000-0000000000f1","issuer":"https://issuer.example.test","subject":"repo:contoso/app:ref:refs/heads/main"}]}'
            }
            $entry = [pscustomobject]@{
                type = 'entra/application-federated-identity-credential'; displayName = 'x'; key = 'id'; name = 'displayName'; children = @()
                source = [pscustomobject]@{
                    kind = 'graph'; apiVersion = 'v1.0'; path = '/applications'; singleton = $false; select = @('id', 'displayName')
                    expand = @('federatedIdentityCredentials'); filter = 'federatedIdentityCredentials/$count ne 0'; headers = [pscustomobject]@{ ConsistencyLevel = 'eventual' }
                }
            }
            $read = Read-MtBackupType -Entry $entry
            $read.Status | Should -Be 'complete'
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                $OutputType -eq 'Json' -and $ConsistencyLevel -eq 'eventual' -and $Filter -eq 'federatedIdentityCredentials/$count ne 0' -and
                $QueryParameters['$count'] -eq 'true' -and $QueryParameters['$expand'] -eq 'federatedIdentityCredentials'
            }
            $value = $read.Objects[0].Value
            $value.ContainsKey('federatedIdentityCredentials@odata.context') | Should -BeFalse
            $value.ContainsKey('@odata.context') | Should -BeFalse
            $value['federatedIdentityCredentials'][0]['subject'].GetValue[string]() | Should -Be 'repo:contoso/app:ref:refs/heads/main'
        }
    }

    It 'sends no $count without ConsistencyLevel: eventual' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { '{"id":"fa4efa4e-0000-4000-8000-0000000000b1","displayName":"Policy"}' }
            $entry = [pscustomobject]@{
                type = 'entra/named-location'; displayName = 'x'; key = 'id'; name = 'displayName'; children = @()
                source = [pscustomobject]@{ kind = 'graph'; apiVersion = 'v1.0'; path = '/identity/conditionalAccess/namedLocations'; singleton = $false; select = $null; expand = $null; filter = $null; headers = $null }
            }
            $null = Read-MtBackupType -Entry $entry
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { -not $QueryParameters }
        }
    }

    Context 'a source with ignoreErrors' {
        BeforeAll {
            function script:New-ReadTestError {
                param([int] $Status, [string] $Code)
                $body = @{ error = @{ code = $Code; message = 'Tenant TLS Tenant Settings does not exist in the DB.' } } | ConvertTo-Json -Compress
                & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
            }
            $script:TlsEntry = [pscustomobject]@{
                type = 'global-secure-access/tls-certificate'; displayName = 'x'; key = 'id'; name = 'name'; children = @()
                source = [pscustomobject]@{
                    kind = 'graph'; apiVersion = 'beta'; path = '/networkAccess/tls/externalCertificateAuthorityCertificates'; singleton = $false
                    select = $null; expand = $null; filter = $null; headers = $null; ignoreErrors = @('404 NotFound')
                }
            }
        }

        It 'reads an error it lists as nothing configured: complete, no objects, no gap' {
            $graphError = New-ReadTestError -Status 404 -Code 'NotFound'
            InModuleScope Maester -Parameters @{ Entry = $script:TlsEntry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'complete'
                $read.Objects.Count | Should -Be 0
                $read.Gaps.Count | Should -Be 0
            }
        }

        It 'still records an error it does not list as a gap' {
            $graphError = New-ReadTestError -Status 404 -Code 'UnknownError'
            InModuleScope Maester -Parameters @{ Entry = $script:TlsEntry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'failed'
                $read.Gaps.Count | Should -Be 1
                $read.Gaps[0].detail | Should -Match '^404 UnknownError'
            }
        }

        It 'reads an error as a gap when the source lists none' {
            $graphError = New-ReadTestError -Status 404 -Code 'NotFound'
            $entry = $script:TlsEntry | ConvertTo-Json -Depth 5 | ConvertFrom-Json
            $entry.source.PSObject.Properties.Remove('ignoreErrors')
            InModuleScope Maester -Parameters @{ Entry = $entry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                (Read-MtBackupType -Entry $Entry).Status | Should -Be 'failed'
            }
        }
    }

    Context 'a source with notLicensedErrors' {
        BeforeAll {
            function script:New-LicenceTestError {
                param([int] $Status, [string] $Code)
                $body = @{ error = @{ code = $Code; message = 'x' } } | ConvertTo-Json -Compress
                & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
            }
            $script:CloudPcEntry = [pscustomobject]@{
                type = 'intune/cloud-provisioning-policy-windows365'; displayName = 'x'; key = 'id'; name = 'displayName'; children = @()
                source = [pscustomobject]@{
                    kind = 'graph'; apiVersion = 'beta'; path = '/deviceManagement/virtualEndpoint/provisioningPolicies'; singleton = $false
                    select = $null; expand = $null; filter = $null; headers = $null; notLicensedErrors = @('403 accessDenied')
                }
            }
        }

        It 'records an error it lists as a notLicensed gap, not forbidden' {
            $graphError = New-LicenceTestError -Status 403 -Code 'accessDenied'
            InModuleScope Maester -Parameters @{ Entry = $script:CloudPcEntry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'notLicensed'
                $read.Objects.Count | Should -Be 0
                $read.Gaps.Count | Should -Be 1
                $read.Gaps[0].reason | Should -Be 'notLicensed'
                $read.Gaps[0].detail | Should -Match '^403 accessDenied'
                $read.Gaps[0].detail | Should -Match 'permission'
            }
        }

        It 'keeps the status of an error it does not list' {
            $graphError = New-LicenceTestError -Status 403 -Code 'Authorization_RequestDenied'
            InModuleScope Maester -Parameters @{ Entry = $script:CloudPcEntry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'forbidden'
                $read.Gaps[0].reason | Should -Be 'forbidden'
            }
        }

        It 'reads the same error as forbidden when the source lists none' {
            $graphError = New-LicenceTestError -Status 403 -Code 'accessDenied'
            $entry = $script:CloudPcEntry | ConvertTo-Json -Depth 5 | ConvertFrom-Json
            $entry.source.PSObject.Properties.Remove('notLicensedErrors')
            InModuleScope Maester -Parameters @{ Entry = $entry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { throw $GraphError }
                (Read-MtBackupType -Entry $Entry).Status | Should -Be 'forbidden'
            }
        }

        It 'gives a keyed source one notLicensed gap when every key fails with an error it lists' {
            $graphError = New-LicenceTestError -Status 403 -Code 'accessDenied'
            $entry = $script:CloudPcEntry | ConvertTo-Json -Depth 5 | ConvertFrom-Json
            $entry.source | Add-Member -NotePropertyName keys -NotePropertyValue @('fa4efa4e.key.one', 'fa4efa4e.key.two')
            InModuleScope Maester -Parameters @{ Entry = $entry; GraphError = $graphError } {
                param($Entry, $GraphError)
                Mock Invoke-MtGraphRequest { if ($RelativeUri.Count -gt 1) { return }; throw $GraphError }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'notLicensed'
                $read.Gaps.Count | Should -Be 1
                $read.Gaps[0].reason | Should -Be 'notLicensed'
            }
        }
    }

    Context 'a source with keys (no list operation)' {
        BeforeAll {
            $script:KeysEntry = [pscustomobject]@{
                type = 'copilot/policy-setting'; displayName = 'Copilot policy setting'; key = 'id'; name = 'id'; children = @()
                source = [pscustomobject]@{
                    kind = 'graph'; apiVersion = 'beta'; path = '/copilot/admin/policySettings'; singleton = $false
                    select = $null; expand = $null; filter = $null; headers = $null
                    keys = @('fa4efa4e.setting.one', 'fa4efa4e.setting.two', 'fa4efa4e.setting.retired'); ignoreErrors = @('404 notFound')
                }
            }
            function script:New-KeyTestError {
                param([int] $Status, [string] $Code)
                $body = @{ error = @{ code = $Code; message = 'x' } } | ConvertTo-Json -Compress
                & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
            }
        }

        It 'reads each key by id, never the collection, and leaves out a key that is not configured' {
            $notFound = New-KeyTestError -Status 404 -Code 'notFound'
            InModuleScope Maester -Parameters @{ Entry = $script:KeysEntry; NotFound = $notFound } {
                param($Entry, $NotFound)
                $script:KeyCalls = [System.Collections.Generic.List[string]]::new()
                Mock Invoke-MtGraphRequest {
                    foreach ($uri in $RelativeUri) { $script:KeyCalls.Add($uri) }
                    if ($RelativeUri.Count -gt 1) { return }
                    switch ($RelativeUri[0]) {
                        'copilot/admin/policySettings/fa4efa4e.setting.one' { '{"@odata.context":"ctx","id":"fa4efa4e.setting.one","value":"1","policyId":"fa4efa4e-0000-4000-8000-0000000000c1"}' }
                        'copilot/admin/policySettings/fa4efa4e.setting.two' { '{"id":"fa4efa4e.setting.two","value":null,"policyId":null}' }
                        default { throw $NotFound }
                    }
                }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'complete'
                $read.Gaps.Count | Should -Be 0
                @($read.Objects.Key) | Should -Be @('fa4efa4e.setting.one', 'fa4efa4e.setting.two')
                $read.Objects[0].Name | Should -Be 'fa4efa4e.setting.one'
                $read.Objects[0].Value.ContainsKey('@odata.context') | Should -BeFalse
                $read.Objects[0].Value['value'].GetValue[string]() | Should -Be '1'
                $script:KeyCalls | Should -Not -Contain 'copilot/admin/policySettings'
            }
        }

        It 'gives the type one forbidden gap when every key is forbidden' {
            $forbidden = New-KeyTestError -Status 403 -Code 'UnknownError'
            InModuleScope Maester -Parameters @{ Entry = $script:KeysEntry; Forbidden = $forbidden } {
                param($Entry, $Forbidden)
                Mock Invoke-MtGraphRequest { if ($RelativeUri.Count -gt 1) { return }; throw $Forbidden }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'forbidden'
                $read.Objects.Count | Should -Be 0
                $read.Gaps.Count | Should -Be 1
                $read.Gaps[0].reason | Should -Be 'forbidden'
                $read.Gaps[0].key | Should -BeNullOrEmpty
            }
        }

        It 'keeps the keys it read and records a gap for a key that failed' {
            $failed = New-KeyTestError -Status 422 -Code 'unprocessableEntity'
            InModuleScope Maester -Parameters @{ Entry = $script:KeysEntry; Failed = $failed } {
                param($Entry, $Failed)
                Mock Invoke-MtGraphRequest {
                    if ($RelativeUri.Count -gt 1) { return }
                    if ($RelativeUri[0] -like '*one') { return '{"id":"fa4efa4e.setting.one","value":"0"}' }
                    throw $Failed
                }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'partial'
                @($read.Objects.Key) | Should -Be @('fa4efa4e.setting.one')
                $read.Gaps.Count | Should -Be 2
                @($read.Gaps.key) | Should -Be @('fa4efa4e.setting.two', 'fa4efa4e.setting.retired')
            }
        }
    }

    Context 'a source with readEach (the list leaves out part of each object)' {
        BeforeAll {
            $script:EachEntry = [pscustomobject]@{
                type = 'entra/identity-governance-lifecycle-workflow'; displayName = 'Identity governance lifecycle workflow'; key = 'id'; name = 'displayName'; children = @()
                source = [pscustomobject]@{
                    kind = 'graph'; apiVersion = 'beta'; path = '/identityGovernance/lifecycleWorkflows/workflows'; singleton = $false
                    select = $null; expand = $null; filter = $null; headers = $null; readEach = $true
                }
            }
            # The list: no tasks and no executionConditions, as Graph returns it.
            $script:EachList = @(
                '{"id":"fa4efa4e-0000-4000-8000-00000000a001","displayName":"Onboard new hire","category":"joiner","isEnabled":true,"version":2}'
                '{"id":"fa4efa4e-0000-4000-8000-00000000a002","displayName":"Offboard leaver","category":"leaver","isEnabled":true,"version":1}'
                '{"id":"fa4efa4e-0000-4000-8000-00000000a003","displayName":"Deleted since the list","category":"mover","isEnabled":false,"version":1}'
            )
            function script:New-EachTestError {
                param([int] $Status, [string] $Code)
                $body = @{ error = @{ code = $Code; message = 'x' } } | ConvertTo-Json -Compress
                & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
            }
        }

        It 'reads each workflow again by id and stores its tasks and executionConditions' {
            $notFound = New-EachTestError -Status 404 -Code 'NotFound'
            InModuleScope Maester -Parameters @{ Entry = $script:EachEntry; List = $script:EachList; NotFound = $notFound } {
                param($Entry, $List, $NotFound)
                $script:EachCalls = [System.Collections.Generic.List[string]]::new()
                Mock Invoke-MtGraphRequest {
                    foreach ($uri in $RelativeUri) { $script:EachCalls.Add($uri) }
                    if ($RelativeUri.Count -gt 1) { return }
                    switch ($RelativeUri[0]) {
                        'identityGovernance/lifecycleWorkflows/workflows' { $List }
                        'identityGovernance/lifecycleWorkflows/workflows/fa4efa4e-0000-4000-8000-00000000a001' {
                            '{"@odata.context":"ctx","id":"fa4efa4e-0000-4000-8000-00000000a001","displayName":"Onboard new hire (renamed)","category":"joiner","isEnabled":true,"version":2,"executionConditions":{"@odata.type":"#microsoft.graph.identityGovernance.triggerAndScopeBasedConditions","scope":{"@odata.type":"#microsoft.graph.identityGovernance.ruleBasedSubjectSet","rule":"(department eq ''Marketing'')"},"trigger":{"@odata.type":"#microsoft.graph.identityGovernance.timeBasedAttributeTrigger","timeBasedAttribute":"employeeHireDate","offsetInDays":0}},"tasks@odata.context":"ctx","tasks":[{"id":"fa4efa4e-0000-4000-8000-00000000b001","displayName":"Enable User Account","executionSequence":1,"taskDefinitionId":"6fc52c9d-398b-4305-9763-15f42c1676fc","arguments":[]}]}'
                        }
                        'identityGovernance/lifecycleWorkflows/workflows/fa4efa4e-0000-4000-8000-00000000a002' {
                            '{"id":"fa4efa4e-0000-4000-8000-00000000a002","displayName":"Offboard leaver","category":"leaver","isEnabled":true,"version":1,"executionConditions":{"@odata.type":"#microsoft.graph.identityGovernance.onDemandExecutionOnly"},"tasks":[]}'
                        }
                        default { throw $NotFound }
                    }
                }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'complete'
                $read.Gaps.Count | Should -Be 0
                # The workflow deleted between the list and its read by id is left out.
                @($read.Objects.Key) | Should -Be @('fa4efa4e-0000-4000-8000-00000000a001', 'fa4efa4e-0000-4000-8000-00000000a002')
                $first = $read.Objects[0]
                $first.Name | Should -Be 'Onboard new hire (renamed)'
                $first.Value.ContainsKey('@odata.context') | Should -BeFalse
                $first.Value['executionConditions']['trigger']['timeBasedAttribute'].GetValue[string]() | Should -Be 'employeeHireDate'
                $first.Value['tasks'].Count | Should -Be 1
                $first.Value['tasks'][0]['displayName'].GetValue[string]() | Should -Be 'Enable User Account'
                $read.Objects[1].Value['tasks'].Count | Should -Be 0
                $script:EachCalls | Should -Contain 'identityGovernance/lifecycleWorkflows/workflows/fa4efa4e-0000-4000-8000-00000000a002'
            }
        }

        It 'keeps a workflow as the list returned it, with a gap, when its read by id fails' {
            $forbidden = New-EachTestError -Status 403 -Code 'accessDenied'
            InModuleScope Maester -Parameters @{ Entry = $script:EachEntry; List = $script:EachList; Forbidden = $forbidden } {
                param($Entry, $List, $Forbidden)
                Mock Invoke-MtGraphRequest {
                    if ($RelativeUri.Count -gt 1) { return }
                    if ($RelativeUri[0] -eq 'identityGovernance/lifecycleWorkflows/workflows') { return $List }
                    if ($RelativeUri[0] -like '*a001') { return '{"id":"fa4efa4e-0000-4000-8000-00000000a001","displayName":"Onboard new hire","tasks":[]}' }
                    throw $Forbidden
                }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'partial'
                @($read.Objects.Key) | Should -Be @('fa4efa4e-0000-4000-8000-00000000a001', 'fa4efa4e-0000-4000-8000-00000000a002', 'fa4efa4e-0000-4000-8000-00000000a003')
                $read.Objects[1].Value.ContainsKey('tasks') | Should -BeFalse
                @($read.Gaps.key) | Should -Be @('fa4efa4e-0000-4000-8000-00000000a002', 'fa4efa4e-0000-4000-8000-00000000a003')
                $read.Gaps[0].reason | Should -Be 'forbidden'
                $read.Gaps[0].detail | Should -Match 'only from the list'
            }
        }

        It 'keeps a workflow as the list returned it, with a gap, when its read by id returns nothing' {
            InModuleScope Maester -Parameters @{ Entry = $script:EachEntry; List = $script:EachList } {
                param($Entry, $List)
                Mock Invoke-MtGraphRequest {
                    if ($RelativeUri.Count -gt 1) { return }
                    if ($RelativeUri[0] -eq 'identityGovernance/lifecycleWorkflows/workflows') { return $List }
                }
                $read = Read-MtBackupType -Entry $Entry
                $read.Status | Should -Be 'partial'
                $read.Objects.Count | Should -Be 3
                $read.Gaps.Count | Should -Be 3
                $read.Gaps[0].reason | Should -Be 'failed'
                $read.Gaps[0].detail | Should -Match 'no object'
            }
        }

        It 'reads only the list when the source does not set readEach' {
            $entry = $script:EachEntry | ConvertTo-Json -Depth 5 | ConvertFrom-Json
            $entry.source.PSObject.Properties.Remove('readEach')
            InModuleScope Maester -Parameters @{ Entry = $entry; List = $script:EachList } {
                param($Entry, $List)
                $script:ListCalls = [System.Collections.Generic.List[string]]::new()
                Mock Invoke-MtGraphRequest { foreach ($uri in $RelativeUri) { $script:ListCalls.Add($uri) }; $List }
                $read = Read-MtBackupType -Entry $Entry
                $read.Objects.Count | Should -Be 3
                @($script:ListCalls) | Should -Be @('identityGovernance/lifecycleWorkflows/workflows')
            }
        }
    }
}
