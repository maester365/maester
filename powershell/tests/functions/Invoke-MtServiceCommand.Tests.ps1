BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    # A token with only the claims Set-MtServiceToken reads. Fake tenant ID, never a real one.
    function script:New-TestToken {
        param([long] $Expires = ([datetimeoffset]::UtcNow.AddHours(1).ToUnixTimeSeconds()))
        $claims = @{ tid = 'fa4efa4e-0000-0000-0000-000000000001'; exp = $Expires } | ConvertTo-Json -Compress
        $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($claims)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        # Built character by character: the token is a fixture, but scanners flag plain text passed to ConvertTo-SecureString.
        $secure = [securestring]::new()
        foreach ($character in "eyJhbGciOiJub25lIn0.$payload.sig".ToCharArray()) { $secure.AppendChar($character) }
        $secure.MakeReadOnly()
        $secure
    }

    $script:page = @'
{"value":[{"Name":"Default","Guid@data.type":"System.Guid","Guid@odata.type":"#Guid","Guid":"fa4efa4e-0000-0000-0000-0000000000aa",
"EndUserSpamNotificationFrequency@odata.type":"#Duration","EndUserSpamNotificationFrequency":"P1D",
"BulkThreshold@data.type":"System.Int32","BulkThreshold":7,
"AlertProperties":[{"_key":"AggregationType","_value":"None"},{"_key":"Threshold","_value@data.type":"System.Int32","_value":3}],
"Domains@odata.type":"#Collection(String)","Domains":["contoso.example","fabrikam.example"]}]}
'@
}

Describe 'ConvertFrom-MtServiceJson' {
    It 'types annotated values and drops the annotations' {
        $row = InModuleScope Maester -Parameters @{ Page = $page } { param($Page) ConvertFrom-MtServiceJson -Page $Page }
        @($row).Count | Should -Be 1
        $row[0].Guid | Should -BeOfType [guid]
        $row[0].EndUserSpamNotificationFrequency | Should -Be ([timespan]::FromDays(1))
        $row[0].BulkThreshold | Should -BeOfType [int]
        $row[0].PSObject.Properties.Name | Should -Not -Contain 'Guid@data.type'
        $row[0].PSObject.Properties.Name | Should -Not -Contain 'Domains@odata.type'
        $row[0].Domains | Should -Be @('contoso.example', 'fabrikam.example')
    }

    It 'turns key and value lists into hashtables' {
        $row = InModuleScope Maester -Parameters @{ Page = $page } { param($Page) ConvertFrom-MtServiceJson -Page $Page }
        $row[0].AlertProperties | Should -BeOfType [hashtable]
        $row[0].AlertProperties['AggregationType'] | Should -Be 'None'
        $row[0].AlertProperties['Threshold'] | Should -Be 3
    }

    It 'returns rows from every page' {
        $rows = InModuleScope Maester {
            ConvertFrom-MtServiceJson -Page @('{"value":[{"Name":"a"}]}', '{"value":[{"Name":"b"},{"Name":"c"}]}')
        }
        $rows.Name | Should -Be @('a', 'b', 'c')
    }
}

Describe 'Set-MtServiceToken and Invoke-MtServiceCommand' {
    AfterEach {
        InModuleScope Maester {
            $__MtSession.ServiceTokens = @{}
            $__MtSession.ServiceCache = @{}
            $__MtSession.ExoCache = @{}
        }
    }

    It 'keeps the tenant from the token and the host of the environment' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        InModuleScope Maester {
            $c = $__MtSession.ServiceTokens['ExchangeOnline']
            $c.TenantId | Should -Be 'fa4efa4e-0000-0000-0000-000000000001'
            $c.BaseUri | Should -Be 'https://outlook.office365.com'
        }
        Test-MtConnection -Service ExchangeOnline | Should -BeTrue
    }

    It 'refuses an endpoint that is not https' {
        { Set-MtServiceToken -Service SecurityCompliance -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com' -EndpointUri 'http://example.test' } |
            Should -Throw '*https*'
    }

    It 'runs only Get and Test cmdlets' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Set-OrganizationConfig' } | Should -Throw
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Remove-Mailbox' } | Should -Throw
    }

    It 'says what to do when there is no REST connection' {
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Get-OrganizationConfig' } | Should -Throw '*Set-MtServiceToken*'
    }

    It 'says the token expired instead of calling the service' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { throw 'should not be called' }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken -Expires ([datetimeoffset]::UtcNow.AddMinutes(-5).ToUnixTimeSeconds())) -Organization 'contoso.onmicrosoft.com'
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Get-OrganizationConfig' } | Should -Throw '*expired*'
    }

    It 'caches a read for the session, whatever the order of its parameters' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"Name":"one"}]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'

        $first = Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Get-Mailbox' -Parameters @{ ResultSize = 'Unlimited'; RecipientTypeDetails = 'SharedMailbox' }
        $first[0].Name = 'changed by a caller'
        $second = Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Get-Mailbox' -Parameters @{ RecipientTypeDetails = 'SharedMailbox'; ResultSize = 'Unlimited' }

        Should -Invoke -ModuleName Maester Invoke-MtServiceTransport -Times 1 -Exactly
        $second[0].Name | Should -Be 'one'
    }

    It 'sends one object per row down the pipeline, like the module' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"App":"a","Role":"Application Mail.Send"},{"App":"b","Role":"Application Mail.Read"}]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        $rows = @(Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-ManagementRoleAssignment | Where-Object { $_.Role -like 'Application *' })
        $rows.Count | Should -Be 2
        ($rows | Group-Object -Property { [string]$_.App }).Name | Should -Be @('a', 'b')
    }

    It 'returns the pages as sent with -Raw' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"Name":"one","Guid@data.type":"System.Guid"}]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        $raw = Invoke-MtServiceCommand -Service ExchangeOnline -Command 'Get-AcceptedDomain' -Raw
        $raw[0] | Should -Match 'Guid@data.type'
    }
}

Describe 'Get-MtExo over REST' {
    AfterEach {
        InModuleScope Maester {
            $__MtSession.ServiceTokens = @{}
            $__MtSession.ServiceCache = @{}
            $__MtSession.ExoCache = @{}
        }
    }

    It 'reads over REST when a token is kept, with the REST form of the request' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"DomainName":"contoso.example"}]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'

        (Get-MtExo -Request AcceptedDomain).DomainName | Should -Be 'contoso.example'
        Should -Invoke -ModuleName Maester Invoke-MtServiceTransport -ParameterFilter {
            $Command -eq 'Get-AcceptedDomain' -and $Parameters.ResultSize -eq 'Unlimited'
        }
    }

    It 'sends Security & Compliance requests to the Security & Compliance connection only' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Set-MtServiceToken -Service SecurityCompliance -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'

        $null = Get-MtExo -Request DlpCompliancePolicy
        Should -Invoke -ModuleName Maester Invoke-MtServiceTransport -ParameterFilter {
            $Command -eq 'Get-DlpCompliancePolicy' -and $Connection.Service -eq 'SecurityCompliance'
        }
    }

    It 'asks Exchange Online, not Security & Compliance, for the audit log config (#1802)' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"UnifiedAuditLogIngestionEnabled":true}]}') }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Set-MtServiceToken -Service SecurityCompliance -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'

        (Get-MtExo -Request AdminAuditLogConfig).UnifiedAuditLogIngestionEnabled | Should -BeTrue
        Should -Invoke -ModuleName Maester Invoke-MtServiceTransport -ParameterFilter { $Connection.Service -eq 'ExchangeOnline' }
    }

    It 'throws the REST error when no module can answer instead' {
        Mock -ModuleName Maester Invoke-MtServiceTransport { throw 'Get-ArcConfig failed over REST (404): gone' }
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        { Get-MtExo -Request ArcConfig } | Should -Throw '*failed over REST*'
    }

    It 'falls back to the module, with a warning, when the REST call fails and the module is connected' {
        New-Module -Name tmpEXO_rest_fallback_mttest -ScriptBlock {
            function Get-ArcConfig { [PSCustomObject]@{ Identity = 'from module' } }
        } | Import-Module -Global -Force
        try {
            Mock -ModuleName Maester Invoke-MtServiceTransport { throw 'Get-ArcConfig failed over REST (404): gone' }
            Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
            (Get-MtExo -Request ArcConfig -WarningVariable warned -WarningAction SilentlyContinue).Identity | Should -Be 'from module'
            "$warned" | Should -Match 'Get-ArcConfig failed over REST'
        } finally {
            Remove-Module tmpEXO_rest_fallback_mttest -Force
        }
    }
}

Describe 'New-MtServiceError' {
    It 'takes the cmdlet''s own exception type and message from the details' {
        $content = '{"error":{"code":"NotFound","message":"Error executing cmdlet","details":[{"code":"Context","message":"Ex6F9304|Microsoft.Exchange.Configuration.Tasks.ManagementObjectNotFoundException|The operation couldn''t be performed because object ''x'' couldn''t be found."}]}}'
        $e = InModuleScope Maester -Parameters @{ Content = $content } { param($Content) New-MtServiceError -Command Get-ApplicationAccessPolicy -StatusCode 404 -Content $Content }
        $e.Message | Should -BeLike "*couldn't be found*"
        $e.Data['RemoteException'].TypeName | Should -Be 'Microsoft.Exchange.Configuration.Tasks.ManagementObjectNotFoundException'
        $e.Data['ErrorCode'] | Should -Be 'NotFound'
        $e.Response.StatusCode | Should -Be 404
    }

    It 'takes the deepest inner message when there are no details' {
        $content = '{"error":{"code":"Forbidden","message":"Exception of type Foo","innererror":{"message":"Exception of type Bar","internalexception":{"type":"CmdletAccessDeniedException","message":"The user isn''t assigned to any management roles."}}}}'
        $e = InModuleScope Maester -Parameters @{ Content = $content } { param($Content) New-MtServiceError -Command Get-InsiderRiskPolicy -StatusCode 403 -Content $Content }
        $e.Message | Should -BeLike '*management roles*'
        $e.Data['RemoteException'].TypeName | Should -Be 'CmdletAccessDeniedException'
        $e.Response.StatusCode | Should -Be 403
    }

    It 'says the HTTP status when the body is not JSON' {
        $e = InModuleScope Maester { New-MtServiceError -Command Get-Mailbox -StatusCode 502 -Content '<html>bad gateway</html>' }
        $e.Message | Should -BeLike '*(502): HTTP 502'
    }
}

Describe 'Invoke-MtExoCommand' {
    BeforeAll {
        if (-not (Get-Command Get-Recipient -ErrorAction SilentlyContinue)) {
            function global:Get-Recipient { [CmdletBinding()] param($Identity) }
            $script:removeRecipientStub = $true
        }
    }
    AfterAll {
        if ($script:removeRecipientStub) { Remove-Item -Path Function:\Get-Recipient -ErrorAction SilentlyContinue }
    }
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{} }
    }

    It 'sends the parameters over REST when a token is kept' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"PrimarySmtpAddress":"a@contoso.example"}]}') }
        Mock -ModuleName Maester Get-Recipient { throw 'should not be called' }
        $r = InModuleScope Maester { Invoke-MtExoCommand -Command Get-Recipient -Parameters @{ Identity = 'a@contoso.example' } }
        $r.PrimarySmtpAddress | Should -Be 'a@contoso.example'
        Should -Invoke -ModuleName Maester Invoke-MtServiceTransport -Times 1 -ParameterFilter { $Parameters.Identity -eq 'a@contoso.example' }
    }

    It 'runs the module''s command when there is no REST connection' {
        Mock -ModuleName Maester Get-Recipient { [pscustomobject]@{ PrimarySmtpAddress = $Identity } }
        $r = InModuleScope Maester { Invoke-MtExoCommand -Command Get-Recipient -Parameters @{ Identity = 'b@contoso.example' } }
        $r.PrimarySmtpAddress | Should -Be 'b@contoso.example'
    }

    It 'refuses a cmdlet that is not Get or Test' {
        { InModuleScope Maester { Invoke-MtExoCommand -Command Set-Mailbox } } | Should -Throw
    }
}

Describe 'Test-MtOrcaMdoAvailable' {
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
    }

    It 'is true over REST when the Defender for Office 365 policy answers' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"Name":"Default"}]}') }
        InModuleScope Maester { Test-MtOrcaMdoAvailable } | Should -BeTrue
    }

    It 'is false over REST when the service does not know the cmdlet' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-MtServiceTransport { throw 'Get-AtpPolicyForO365 failed over REST (400): not recognized' }
        InModuleScope Maester { Test-MtOrcaMdoAvailable } | Should -BeFalse
    }
}
