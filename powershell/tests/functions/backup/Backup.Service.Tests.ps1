# Backup of the Exchange Online, Security & Compliance and Teams types: cmdlet catalogue entries read over REST
# (Read-MtBackupServiceType), the background reads (Start-, Receive-, Stop-MtBackupServiceRead) and how
# Backup-MtTenant selects and records them. The service is a mock of Invoke-MtServiceCommand, or for the background
# reads a local HTTP listener that stands in for the Teams configuration API. Fake ids and domains only.
BeforeAll {
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue-service").Path

    function script:Get-TestEntry {
        param([string] $Type)
        Get-MtBackupCatalogue -CataloguePath $script:CataloguePath | Where-Object type -EQ $Type
    }

    # An error as the transport throws it for a failed admin API call (New-MtServiceError).
    function script:New-TestServiceError {
        param([string] $Command, [int] $Status, [string] $Message)
        $content = @{ error = @{ code = 'x'; message = $Message } } | ConvertTo-Json -Compress
        & (Get-Module Maester) { param($c, $s, $b) New-MtServiceError -Command $c -StatusCode $s -Content $b } $Command $Status $content
    }

    # A page of the Exchange admin API: rows in value, with the type annotations it puts beside typed values.
    $script:RemoteDomainPage = @'
{"@odata.context":"https://outlook.office365.com/adminapi/beta/x/$metadata#Collection(Exchange.GenericHashTable)","adminapi.warnings@odata.type":"#Collection(String)","@adminapi.warnings":[],"value":[
{"Identity":"Default","Name":"Default","DomainName":"*","Guid@data.type":"System.Guid","Guid@odata.type":"#Guid","Guid":"fa4efa4e-0000-4000-8000-000000000d01","AutoReplyEnabled":false,"WhenChanged@data.type":"System.DateTime","WhenChanged":"2026-01-01T00:00:00Z"},
{"Identity":"Partner","Name":"Partner","DomainName":"fabrikam.example","Labels":[{"_key":"fr-FR","_value":"Partenaire"},{"_key":"en-US","_value":"Partner"}],"AutoReplyEnabled":true}
]}
'@
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Get-MtBackupServiceConnectionName' {
    It 'names the REST connection of each endpoint Backup-MtTenant reads' -ForEach @(
        @{ Endpoint = 'exchange'; Expected = 'ExchangeOnline' }
        @{ Endpoint = 'compliance'; Expected = 'SecurityCompliance' }
        @{ Endpoint = 'teams'; Expected = 'Teams' }
        @{ Endpoint = 'sharepoint'; Expected = 'SharePointOnline' }
    ) {
        $entry = [pscustomobject]@{ source = [pscustomobject]@{ kind = 'cmdlet'; endpoint = $Endpoint } }
        & (Get-Module Maester) { param($e) Get-MtBackupServiceConnectionName -Entry $e } $entry | Should -Be $Expected
    }

    It 'returns nothing for a Graph entry' {
        $entry = [pscustomobject]@{ source = [pscustomobject]@{ kind = 'graph'; endpoint = 'exchange' } }
        & (Get-Module Maester) { param($e) Get-MtBackupServiceConnectionName -Entry $e } $entry | Should -BeNullOrEmpty
    }
}

Describe 'ConvertFrom-MtBackupServiceHashtable' {
    BeforeAll {
        function script:Convert-TestJson {
            param([string] $Json)
            & (Get-Module Maester) { param($j) (ConvertFrom-MtBackupServiceHashtable -Node ([System.Text.Json.Nodes.JsonNode]::Parse($j))).ToJsonString() } $Json
        }
    }

    It 'stores a list of _key/_value entries as an object, whatever order the service sent them in' {
        $first = Convert-TestJson '{"Names":[{"_key":"en-US","_value":"A"},{"_key":"ar","_value":"B"}]}'
        $second = Convert-TestJson '{"Names":[{"_key":"ar","_value":"B"},{"_key":"en-US","_value":"A"}]}'
        $first | Should -BeExactly '{"Names":{"ar":"B","en-US":"A"}}'
        $second | Should -BeExactly $first
    }

    It 'converts nested hashtables and keeps other lists as they are' {
        Convert-TestJson '{"x":[{"_key":"b","_value":[{"_key":"z","_value":null}]}],"y":[1,2],"e":[],"o":[{"_key":"a"}]}' |
            Should -BeExactly '{"x":{"b":{"z":null}},"y":[1,2],"e":[],"o":[{"_key":"a"}]}'
    }

    It 'keeps a list whose keys repeat, since an object cannot hold them' {
        Convert-TestJson '[{"_key":"a","_value":1},{"_key":"a","_value":2}]' | Should -BeExactly '[{"_key":"a","_value":1},{"_key":"a","_value":2}]'
    }
}

Describe 'Read-MtBackupServiceType' {
    BeforeEach {
        $script:ServiceCalls = [System.Collections.Generic.List[object]]::new()
        $script:ServicePages = @{ 'Get-RemoteDomain' = @($script:RemoteDomainPage) }
        Mock -ModuleName Maester Invoke-MtServiceCommand {
            $script:ServiceCalls.Add([pscustomobject]@{ Service = $Service; Command = $Command; Raw = [bool]$Raw })
            $answer = $script:ServicePages[$Command]
            if ($answer -is [System.Exception]) { throw $answer }
            return , ([string[]]@($answer))
        }
    }

    It 'reads the cmdlet over REST as raw pages and keys each row by the catalogue''s key' {
        $entry = Get-TestEntry 'exchange/remote-domain'
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } $entry

        $read.Status | Should -Be 'complete'
        @($read.Gaps).Count | Should -Be 0
        @($read.Objects.Key) | Should -Be @('Default', 'Partner')
        @($read.Objects.Name) | Should -Be @('Default', 'Partner')
        $script:ServiceCalls | Should -HaveCount 1
        $script:ServiceCalls[0].Service | Should -Be 'ExchangeOnline'
        $script:ServiceCalls[0].Command | Should -Be 'Get-RemoteDomain'
        $script:ServiceCalls[0].Raw | Should -BeTrue
    }

    It 'leaves out the admin API''s type annotations and stores hashtables as objects' {
        $entry = Get-TestEntry 'exchange/remote-domain'
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } $entry
        $default = $read.Objects[0].Value.ToJsonString()
        $default | Should -Not -Match '@data.type|@odata.type|@odata.context|adminapi'
        $default | Should -BeLike '*"Guid":"fa4efa4e-0000-4000-8000-000000000d01"*'
        $read.Objects[1].Value['Labels'].ToJsonString() | Should -BeExactly '{"en-US":"Partner","fr-FR":"Partenaire"}'
    }

    It 'stores a singleton under an empty key, named after the catalogue entry' {
        $script:ServicePages['Get-OrganizationConfig'] = @('{"value":[{"Identity":"contoso.example","Name":"contoso.example","AuditDisabled":false}]}')
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } (Get-TestEntry 'exchange/organization-config')
        $read.Objects | Should -HaveCount 1
        $read.Objects[0].Key | Should -BeExactly ''
        $read.Objects[0].Name | Should -Be 'Organization config'
    }

    It 'reads a Teams answer, a bare array, through the Teams connection' {
        $script:ServicePages['Get-CsTeamsMeetingPolicy'] = @('[{"Identity":"Global","AllowCloudRecording":true},{"Identity":"Tag:Restricted","AllowCloudRecording":false}]')
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } (Get-TestEntry 'teams/meeting-policy')
        @($read.Objects.Key) | Should -Be @('Global', 'Tag:Restricted')
        $script:ServiceCalls[0].Service | Should -Be 'Teams'
    }

    It 'gives a forbidden gap for a cmdlet the role cannot run' {
        $script:ServicePages['Get-DlpCompliancePolicy'] = New-TestServiceError -Command 'Get-DlpCompliancePolicy' -Status 403 -Message 'cmdlet Get-DlpCompliancePolicy is not present in the role definition of the current user'
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } (Get-TestEntry 'purview/dlp-compliance-policy')
        $read.Status | Should -Be 'forbidden'
        $read.Gaps | Should -HaveCount 1
        $read.Gaps[0].reason | Should -Be 'forbidden'
        $read.Gaps[0].detail | Should -BeLike '403*role definition*'
        $script:ServiceCalls[0].Service | Should -Be 'SecurityCompliance'
    }

    It 'reads an error the entry ignores as nothing configured' {
        $script:ServicePages['Get-ApplicationAccessPolicy'] = New-TestServiceError -Command 'Get-ApplicationAccessPolicy' -Status 404 -Message 'The operation couldn''t be performed because object couldn''t be found.'
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } (Get-TestEntry 'exchange/application-access-policy')
        $read.Status | Should -Be 'complete'
        @($read.Objects).Count | Should -Be 0
        @($read.Gaps).Count | Should -Be 0
    }

    It 'records a row without its key as a gap and keeps the others' {
        $script:ServicePages['Get-RemoteDomain'] = @('{"value":[{"Name":"NoIdentity"},{"Identity":"Default","Name":"Default"}]}')
        $read = & (Get-Module Maester) { param($e) Read-MtBackupServiceType -Entry $e } (Get-TestEntry 'exchange/remote-domain')
        $read.Status | Should -Be 'partial'
        @($read.Objects.Key) | Should -Be @('Default')
        $read.Gaps[0].detail | Should -BeLike "*key property 'Identity'*"
    }

    It 'takes the error of a background read without asking the service again' {
        $failure = [System.Management.Automation.ErrorRecord]::new((New-TestServiceError -Command 'Get-RemoteDomain' -Status 403 -Message 'denied'), 'x', 'ReadError', $null)
        $read = & (Get-Module Maester) { param($e, $f) Read-MtBackupServiceType -Entry $e -Failure $f } (Get-TestEntry 'exchange/remote-domain') $failure
        $read.Status | Should -Be 'forbidden'
        $script:ServiceCalls | Should -HaveCount 0
    }
}

Describe 'Start-, Receive- and Stop-MtBackupServiceRead' {
    BeforeAll {
        # A local stand-in for the Teams configuration API: GET /Skype.Policy/configurations/<type>.
        $port = Get-Random -Minimum 20000 -Maximum 40000
        $script:Prefix = "http://localhost:$port/"
        $script:Listener = [System.Net.HttpListener]::new()
        $script:Listener.Prefixes.Add($script:Prefix)
        $script:Listener.Start()
        $script:Server = [powershell]::Create()
        $null = $script:Server.AddScript({
                param($Listener)
                while ($Listener.IsListening) {
                    try { $context = $Listener.GetContext() } catch { break }
                    $path = $context.Request.Url.AbsolutePath
                    $status = 200
                    $body = if ($path -like '*/TeamsMeetingPolicy') {
                        '[{"Identity":"Global","AllowCloudRecording":true}]'
                    } else {
                        $status = 500
                        '{"error":{"code":"x","message":"server error"}}'
                    }
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
                    $context.Response.StatusCode = $status
                    $context.Response.ContentType = 'application/json'
                    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                    $context.Response.Close()
                }
            }).AddArgument($script:Listener)
        $script:ServerAsync = $script:Server.BeginInvoke()
    }

    AfterAll {
        $script:Listener.Stop()
        $script:Listener.Close()
        $script:Server.Dispose()
    }

    BeforeEach {
        & (Get-Module Maester) {
            param($prefix)
            $__MtSession.ServiceCache = @{}
            $token = [System.Security.SecureString]::new()
            foreach ($character in 'fake-token'.ToCharArray()) { $token.AppendChar($character) }
            $__MtSession.ServiceTokens = @{
                Teams = [pscustomobject]@{
                    Service = 'Teams'; BaseUri = $prefix.TrimEnd('/'); TenantId = 'fa4efa4e-0000-4000-8000-000000000000'
                    AccessToken = $token; ExpiresOn = $null
                }
            }
        } $script:Prefix
    }

    AfterEach {
        & (Get-Module Maester) { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{} }
    }

    It 'reads in the background and puts the pages in the session cache that Invoke-MtServiceCommand reads' {
        $entry = Get-TestEntry 'teams/meeting-policy'
        $rows = & (Get-Module Maester) {
            param($e)
            $handle = Start-MtBackupServiceRead -Entry @($e)
            try {
                $failure = Receive-MtBackupServiceRead -Handle $handle -Type 'teams/meeting-policy'
                if ($failure) { throw $failure }
                $key = Get-MtServiceCacheKey -Service Teams -Command 'Get-CsTeamsMeetingPolicy'
                $__MtSession.ServiceCache.ContainsKey($key) | Should -BeTrue
                Invoke-MtServiceCommand -Service Teams -Command 'Get-CsTeamsMeetingPolicy'
            } finally {
                Stop-MtBackupServiceRead -Handle $handle
            }
        } $entry
        @($rows).Count | Should -Be 1
        $rows[0].Identity | Should -Be 'Global'
    }

    It 'returns the error of a failed read and caches nothing' {
        $entry = [pscustomobject]@{ type = 'teams/messaging-policy'; source = [pscustomobject]@{ kind = 'cmdlet'; endpoint = 'teams'; command = 'Get-CsTeamsMessagingPolicy'; parameters = $null } }
        $failure = & (Get-Module Maester) {
            param($e)
            $handle = Start-MtBackupServiceRead -Entry @($e)
            try { Receive-MtBackupServiceRead -Handle $handle -Type 'teams/messaging-policy' } finally { Stop-MtBackupServiceRead -Handle $handle }
        } $entry
        $failure | Should -BeOfType [System.Management.Automation.ErrorRecord]
        $failure.Exception.Message | Should -BeLike '*(500)*'
        & (Get-Module Maester) { $__MtSession.ServiceCache.Count } | Should -Be 0
    }

    It 'reads the type again when its background read ended with <Case>' -ForEach @(
        @{ Case = 'no output'; Script = '' }
        @{ Case = 'nothing in its output'; Script = '$null' }
        @{ Case = 'no pages'; Script = ', ([string[]]@())' }
    ) {
        $entry = Get-TestEntry 'teams/meeting-policy'
        $result = & (Get-Module Maester) {
            param($e, $s)
            $powershell = [powershell]::Create()
            $null = $powershell.AddScript($s)
            $key = Get-MtServiceCacheKey -Service Teams -Command 'Get-CsTeamsMeetingPolicy'
            $handle = @{ Reads = @{ ([string]$e.type) = @{ PowerShell = $powershell; Async = $powershell.BeginInvoke(); Key = $key } } }
            $failure = Receive-MtBackupServiceRead -Handle $handle -Type $e.type
            $cached = $__MtSession.ServiceCache.ContainsKey($key)
            @{ Failure = $failure; Cached = $cached; Read = Read-MtBackupServiceType -Entry $e -Failure $failure }
        } $entry $Script
        $result.Failure | Should -BeNullOrEmpty
        $result.Cached | Should -BeFalse
        $result.Read.Gaps | Should -HaveCount 0
        $result.Read.Status | Should -Be 'complete'
        @($result.Read.Objects.Key) | Should -Be @('Global')
    }

    It 'starts nothing for a service with no token, and nothing is received for it' {
        $entry = Get-TestEntry 'exchange/remote-domain'
        & (Get-Module Maester) {
            param($e)
            $handle = Start-MtBackupServiceRead -Entry @($e)
            $handle.Reads.Count | Should -Be 0
            Receive-MtBackupServiceRead -Handle $handle -Type 'exchange/remote-domain' | Should -BeNullOrEmpty
            Stop-MtBackupServiceRead -Handle $handle
        } $entry
    }
}

Describe 'Backup-MtTenant with Exchange Online, Security & Compliance and Teams types' {
    BeforeEach {
        $script:Written = [System.Collections.Generic.List[object]]::new()
        $script:Manifest = $null
        $script:Connected = @('ExchangeOnline')
        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }
        Mock -ModuleName Maester Get-MtBackupSnapshot { @() }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
            $lock
        }
        Mock -ModuleName Maester Write-MtBackupObject {
            $script:Written.Add([pscustomobject]@{ Type = $Type; Key = $Key; Json = $ObjectJson; ApiVersion = $ApiVersion; Source = $Source; Volatile = $VolatileProperty })
            [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key" }
        }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; '/store/snapshots/x.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Invoke-MtGraphRequest { '{"id":"fa4efa4e-0000-4000-8000-00000000b001","displayName":"Offices"}' }
        Mock -ModuleName Maester Get-MtServiceConnection { if ($script:Connected -contains $Service) { [pscustomobject]@{ Service = $Service } } }
        # The background reads are covered above; here every read is answered by Invoke-MtServiceCommand.
        Mock -ModuleName Maester Start-MtBackupServiceRead { $null }
        Mock -ModuleName Maester Invoke-MtServiceCommand {
            switch ($Command) {
                'Get-RemoteDomain' { return , ([string[]]@($script:RemoteDomainPage)) }
                'Get-OrganizationConfig' { return , ([string[]]@('{"value":[{"Identity":"contoso.example","AuditDisabled":false}]}')) }
                'Get-ApplicationAccessPolicy' { return , ([string[]]@('{"value":[]}')) }
            }
            throw "No mock answer for $Command"
        }
    }

    It 'reads the enabled cmdlet types of the connected services and records the cmdlet each was read with' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.Status | Should -Be 'complete'
        $remote = @($script:Written | Where-Object Type -EQ 'exchange/remote-domain')
        @($remote.Key) | Should -Be @('Default', 'Partner')
        $remote[0].ApiVersion | Should -Be 'rest'
        $remote[0].Source | Should -Be 'Get-RemoteDomain'
        $remote[0].Volatile | Should -Contain 'WhenChanged'
        $remote[0].Json | Should -Not -Match '@data.type'
        ($script:Written | Where-Object Type -EQ 'exchange/organization-config').Key | Should -BeExactly ''
        ($script:Manifest.types | Where-Object type -EQ 'exchange/remote-domain').status | Should -Be 'complete'
        Should -Invoke -ModuleName Maester Start-MtBackupServiceRead -Times 1 -Exactly
    }

    It 'skips the types of a service with no REST token, and a disabled type, and lists them as skipped' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath
        foreach ($type in 'purview/dlp-compliance-policy', 'teams/meeting-policy', 'exchange/journal-rule') {
            ($script:Manifest.types | Where-Object type -EQ $type).status | Should -Be 'skipped'
        }
        Should -Invoke -ModuleName Maester Invoke-MtServiceCommand -Times 0 -ParameterFilter { $Service -ne 'ExchangeOnline' }
    }

    It 'warns once per service when the run named the service and it has no token' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service exchange, teams -WarningVariable warnings -WarningAction SilentlyContinue
        @($warnings | Where-Object { "$_" -like '*Teams*no REST token*' }) | Should -HaveCount 1
        @($warnings | Where-Object { "$_" -like '*ExchangeOnline*' }) | Should -HaveCount 0
    }

    It 'says nothing when a default run skips a service with no token' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -WarningVariable warnings -WarningAction SilentlyContinue
        @($warnings | Where-Object { "$_" -like '*no REST token*' }) | Should -HaveCount 0
    }

    It 'lists the REST reads with -WhatIf and reads nothing' {
        $script:Connected = @('ExchangeOnline', 'Teams')
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service teams -WhatIf -InformationVariable info 6>$null
        Should -Invoke -ModuleName Maester Invoke-MtServiceCommand -Times 0
        Should -Invoke -ModuleName Maester Write-MtBackupManifest -Times 0
    }
}
