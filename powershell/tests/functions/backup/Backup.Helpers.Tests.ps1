# The backup helpers that do not touch the engine: the JSON copy and the error classification.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'ConvertTo-MtBackupValue' {
    It 'copies an object, writes dates as ISO 8601 text and leaves out the top-level @odata.context' {
        InModuleScope Maester {
            $source = ConvertFrom-Json '{"@odata.context":"x","@odata.type":"#t","id":"1","rules@odata.context":"z","when":"2026-01-02T03:04:05Z","part":"2026-01-02T03:04:05.1200000Z","local":"2026-01-02T03:04:05","n":1.5,"b":false,"list":[{"@odata.context":"y"}],"empty":[],"nothing":null}'
            $json = ConvertTo-MtBackupJson -InputObject (ConvertTo-MtBackupValue -InputObject $source -RemoveAnnotation)
            $json | Should -Be '{"@odata.type":"#t","id":"1","when":"2026-01-02T03:04:05Z","part":"2026-01-02T03:04:05.12Z","local":"2026-01-02T03:04:05","n":1.5,"b":false,"list":[{"@odata.context":"y"}],"empty":[],"nothing":null}'
        }
    }

    It 'never changes the object it copies' {
        InModuleScope Maester {
            $source = [pscustomobject]@{ id = '1'; inner = [pscustomobject]@{ a = 1 } }
            $copy = ConvertTo-MtBackupValue -InputObject $source
            $copy['inner']['b'] = 2
            $copy['extra'] = 'x'
            $source.PSObject.Properties.Name | Should -Be @('id', 'inner')
            $source.inner.PSObject.Properties.Name | Should -Be @('a')
        }
    }

    It 'writes a date with an offset in UTC, whatever the time zone of the computer' {
        InModuleScope Maester {
            $date = [datetimeoffset]::new(2026, 1, 2, 5, 4, 5, [timespan]::FromHours(2))
            ConvertTo-MtBackupValue -InputObject $date | Should -Be '2026-01-02T03:04:05Z'
            ConvertTo-MtBackupValue -InputObject $date.LocalDateTime | Should -Be '2026-01-02T03:04:05Z'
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
}

Describe 'Read-MtBackupType' {
    It 'sends $count=true with an advanced query (ConsistencyLevel: eventual) and stores the expanded navigation without its annotation' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest {
                [pscustomobject]@{
                    '@odata.context'                               = 'ctx'
                    id                                             = 'fa4efa4e-0000-4000-8000-0000000000a1'
                    displayName                                    = 'App with a federated credential'
                    'federatedIdentityCredentials@odata.context'   = 'ctx'
                    federatedIdentityCredentials                   = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-0000000000f1'; issuer = 'https://issuer.example.test'; subject = 'repo:contoso/app:ref:refs/heads/main' })
                }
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
                $ConsistencyLevel -eq 'eventual' -and $Filter -eq 'federatedIdentityCredentials/$count ne 0' -and
                $QueryParameters['$count'] -eq 'true' -and $QueryParameters['$expand'] -eq 'federatedIdentityCredentials'
            }
            $value = $read.Objects[0].Value
            $value.Contains('federatedIdentityCredentials@odata.context') | Should -BeFalse
            $value['federatedIdentityCredentials'][0]['subject'] | Should -Be 'repo:contoso/app:ref:refs/heads/main'
        }
    }

    It 'sends no $count without ConsistencyLevel: eventual' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-0000000000b1'; displayName = 'Policy' } }
            $entry = [pscustomobject]@{
                type = 'entra/named-location'; displayName = 'x'; key = 'id'; name = 'displayName'; children = @()
                source = [pscustomobject]@{ kind = 'graph'; apiVersion = 'v1.0'; path = '/identity/conditionalAccess/namedLocations'; singleton = $false; select = $null; expand = $null; filter = $null; headers = $null }
            }
            $null = Read-MtBackupType -Entry $entry
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { -not $QueryParameters }
        }
    }
}
