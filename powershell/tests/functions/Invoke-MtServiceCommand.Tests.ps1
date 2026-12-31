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

Describe 'Teams over REST' {
    BeforeAll {
        if (-not (Get-Command Get-CsTeamsMeetingPolicy -ErrorAction SilentlyContinue)) {
            function global:Get-CsTeamsMeetingPolicy { [CmdletBinding()] param($Identity) }
            $script:removeTeamsStub = $true
        }
    }
    AfterAll {
        if ($script:removeTeamsStub) { Remove-Item -Path Function:\Get-CsTeamsMeetingPolicy -ErrorAction SilentlyContinue }
    }
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.TeamsCache = @{} }
    }

    It 'keeps a Teams token without an organization, on the Teams host' {
        Set-MtServiceToken -Service Teams -AccessToken (New-TestToken)
        InModuleScope Maester { $__MtSession.ServiceTokens['Teams'].BaseUri | Should -Be 'https://api.interfaces.records.teams.microsoft.com' }
        Test-MtConnection -Service Teams | Should -BeTrue
    }

    It 'still needs an organization for Exchange Online' {
        { Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) } | Should -Throw '*Organization*'
    }

    It 'reads the policy type with a GET and picks the Identity from it' {
        Set-MtServiceToken -Service Teams -AccessToken (New-TestToken)
        Mock -ModuleName Maester Invoke-WebRequest {
            [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '[{"Identity":"Global","AllowAnonymousUsersToJoinMeeting":false},{"Identity":"Tag:Guests","AllowAnonymousUsersToJoinMeeting":true}]' }
        }
        $global = Invoke-MtServiceCommand -Service Teams -Command Get-CsTeamsMeetingPolicy -Parameters @{ Identity = 'Global' }
        @($global).Count | Should -Be 1
        $global.AllowAnonymousUsersToJoinMeeting | Should -BeFalse
        $tag = Invoke-MtServiceCommand -Service Teams -Command Get-CsTeamsMeetingPolicy -Parameters @{ Identity = 'Guests' }
        $tag.Identity | Should -Be 'Tag:Guests'
        @(Invoke-MtServiceCommand -Service Teams -Command Get-CsTeamsMeetingPolicy).Count | Should -Be 2
        # One request: the type is read once and cached, whatever the Identity.
        Should -Invoke -ModuleName Maester Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -eq 'https://api.interfaces.records.teams.microsoft.com/Skype.Policy/configurations/TeamsMeetingPolicy'
        }
    }

    It 'refuses a Teams cmdlet with no REST form, and parameters other than Identity' {
        Set-MtServiceToken -Service Teams -AccessToken (New-TestToken)
        { Invoke-MtServiceCommand -Service Teams -Command Get-CsTeamsSettingsCustomApp } | Should -Throw '*no REST form*'
        { Invoke-MtServiceCommand -Service Teams -Command Get-CsTeamsMeetingPolicy -Parameters @{ Filter = 'x' } } | Should -Throw '*only -Identity*'
    }

    It 'Invoke-MtTeamsCommand reads over REST with a token' {
        Set-MtServiceToken -Service Teams -AccessToken (New-TestToken)
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('[{"Identity":"Global","AllowPSTNUsersToBypassLobby":false}]') }
        Mock -ModuleName Maester Get-CsTeamsMeetingPolicy { throw 'should not be called' }
        $policy = InModuleScope Maester { Invoke-MtTeamsCommand -Command Get-CsTeamsMeetingPolicy -Identity Global }
        $policy.Identity | Should -Be 'Global'
    }

    It 'Invoke-MtTeamsCommand runs the module''s command without a token' {
        Mock -ModuleName Maester Get-CsTeamsMeetingPolicy { [pscustomobject]@{ Identity = $Identity } }
        $policy = InModuleScope Maester { Invoke-MtTeamsCommand -Command Get-CsTeamsMeetingPolicy -Identity Global }
        $policy.Identity | Should -Be 'Global'
    }
}

Describe 'SharePoint Online over REST' {
    BeforeAll {
        if (-not (Get-Command Get-PnPTenant -ErrorAction SilentlyContinue)) {
            function global:Get-PnPTenant { [CmdletBinding()] param() }
            $script:removePnPStub = $true
        }
        $script:spoTenant = '{"SharingCapability":2,"ODBSharingCapability":3,"DefaultSharingLinkType":1,"DefaultLinkPermission":1,"FileAnonymousLinkType":2,"FolderAnonymousLinkType":0,"SharingDomainRestrictionMode":9,"LegacyAuthProtocolsEnabled":true,"EmailAttestationReAuthDays":30,"SharingAllowedDomainList":null,"CoreDefaultShareLinkScope":-1,"OneDriveDefaultShareLinkScope":2}'
    }
    AfterAll {
        if ($script:removePnPStub) { Remove-Item -Path Function:\Get-PnPTenant -ErrorAction SilentlyContinue }
    }
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.SpoCache = @{} }
    }

    It 'keeps the token on the admin host named after the initial domain' {
        Set-MtServiceToken -Service SharePointOnline -AccessToken (New-TestToken) -Organization 'Contoso.onmicrosoft.com'
        InModuleScope Maester { $__MtSession.ServiceTokens['SharePointOnline'].BaseUri | Should -Be 'https://contoso-admin.sharepoint.com' }
        Test-MtConnection -Service SharePointOnline | Should -BeTrue
    }

    It 'takes the admin host as given, and needs it or the initial domain' {
        Set-MtServiceToken -Service SharePointOnline -AccessToken (New-TestToken) -EndpointUri 'https://fabrikam-admin.sharepoint.com/'
        InModuleScope Maester { $__MtSession.ServiceTokens['SharePointOnline'].BaseUri | Should -Be 'https://fabrikam-admin.sharepoint.com' }
        { Set-MtServiceToken -Service SharePointOnline -AccessToken (New-TestToken) } | Should -Throw '*initial domain*'
        InModuleScope Maester { Get-MtServiceEndpoint -Service SharePointOnline -Environment O365USGovGCCHigh -Organization 'contoso.onmicrosoft.us' } |
            Should -Be 'https://contoso-admin.sharepoint.us'
    }

    It 'reads the tenant settings with one GET and names the values as Get-PnPTenant does' {
        Set-MtServiceToken -Service SharePointOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = $script:spoTenant } }
        Mock -ModuleName Maester Get-PnPTenant { throw 'should not be called' }
        $tenant = Get-MtSpo
        $tenant.SharingCapability | Should -Be 'ExternalUserAndGuestSharing'
        $tenant.OneDriveSharingCapability | Should -Be 'ExistingExternalUserSharingOnly'
        $tenant.DefaultSharingLinkType | Should -Be 'Direct'
        $tenant.DefaultLinkPermission | Should -Be 'View'
        $tenant.FileAnonymousLinkType | Should -Be 'Edit'
        $tenant.FolderAnonymousLinkType | Should -Be 'None'
        # A number with no known name stays a number; other values stay as sent.
        $tenant.CoreDefaultShareLinkScope | Should -Be 'Uninitialized'
        $tenant.OneDriveDefaultShareLinkScope | Should -Be 'SpecificPeople'
        $tenant.SharingDomainRestrictionMode | Should -Be 9
        $tenant.LegacyAuthProtocolsEnabled | Should -BeTrue
        $tenant.EmailAttestationReAuthDays | Should -Be 30
        $null = Get-MtSpo
        # Get-PnPTenant and Get-SPOTenant read the same resource, so they share one cached read.
        $null = Invoke-MtServiceCommand -Service SharePointOnline -Command Get-PnPTenant
        Should -Invoke -ModuleName Maester Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -eq 'https://contoso-admin.sharepoint.com/_api/SPO.Tenant'
        }
    }

    It 'names <Property> <Number> as Get-PnPTenant does: <Name>' -ForEach @(
        @{ Property = 'ConditionalAccessPolicy'; Number = 0; Name = 'AllowFullAccess' }
        @{ Property = 'ConditionalAccessPolicy'; Number = 1; Name = 'AllowLimitedAccess' }
        @{ Property = 'ConditionalAccessPolicy'; Number = 2; Name = 'BlockAccess' }
        @{ Property = 'ConditionalAccessPolicy'; Number = 3; Name = 'AuthenticationContext' }
        @{ Property = 'MarkNewFilesSensitiveByDefault'; Number = 0; Name = 'AllowExternalSharing' }
        @{ Property = 'MarkNewFilesSensitiveByDefault'; Number = 1; Name = 'BlockExternalSharing' }
        @{ Property = 'FileAnonymousLinkType'; Number = 3; Name = 'ViewUpload' }
        @{ Property = 'FolderAnonymousLinkType'; Number = 3; Name = 'ViewUpload' }
    ) {
        $tenant = InModuleScope Maester -Parameters @{ Tenant = [pscustomobject]@{ $Property = $Number } } { param($Tenant) ConvertFrom-MtSpoTenant -Tenant $Tenant }
        $tenant.$Property | Should -BeExactly $Name
    }

    It 'refuses a SharePoint cmdlet with no REST form, and parameters' {
        Set-MtServiceToken -Service SharePointOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        { Invoke-MtServiceCommand -Service SharePointOnline -Command Get-PnPSite } | Should -Throw '*no REST form*'
        { Invoke-MtServiceCommand -Service SharePointOnline -Command Get-SPOTenant -Parameters @{ Detailed = $true } } | Should -Throw '*no parameters*'
    }

    It 'reads through PnP without a token' {
        Mock -ModuleName Maester Get-PnPTenant { [pscustomobject]@{ SharingCapability = 'Disabled' } }
        (Get-MtSpo).SharingCapability | Should -Be 'Disabled'
        Should -Invoke -ModuleName Maester Get-PnPTenant -Times 1 -Exactly
    }
}

Describe 'Test-MtTeamsAllowAllKnownDomain' {
    It 'reads the module form: a type name with AllowAllKnownDomains' {
        $value = [pscustomobject]@{}
        $value.PSObject.TypeNames.Insert(0, 'Deserialized.Microsoft.Rtc.Management.WritableConfig.Policy.Edge.AllowAllKnownDomains')
        InModuleScope Maester -Parameters @{ Value = $value } { param($Value) Test-MtTeamsAllowAllKnownDomain -AllowedDomains $Value } | Should -BeTrue
    }

    It 'reads the REST form: an empty object' {
        $value = InModuleScope Maester { (ConvertFrom-MtServiceJson -Page '[{"Identity":"Global","AllowedDomains":{}}]')[0].AllowedDomains }
        InModuleScope Maester -Parameters @{ Value = $value } { param($Value) Test-MtTeamsAllowAllKnownDomain -AllowedDomains $Value } | Should -BeTrue
    }

    It 'is false for a list of domains, from the module or over REST' {
        $rest = InModuleScope Maester { (ConvertFrom-MtServiceJson -Page '[{"Identity":"Global","AllowedDomains":{"AllowedDomain":[{"Domain":"contoso.example"}]}}]')[0].AllowedDomains }
        $module = [pscustomobject]@{ AllowedDomain = @('Domain=contoso.example') }
        foreach ($value in $rest, $module) {
            InModuleScope Maester -Parameters @{ Value = $value } { param($Value) Test-MtTeamsAllowAllKnownDomain -AllowedDomains $Value } | Should -BeFalse
        }
    }

    It 'is false when there is no value' {
        InModuleScope Maester { Test-MtTeamsAllowAllKnownDomain -AllowedDomains $null } | Should -BeFalse
    }
}

Describe 'Security & Compliance regional host' {
    AfterEach {
        InModuleScope Maester {
            $__MtSession.ServiceTokens = @{}
            $__MtSession.ServiceCache = @{}
            $__MtSession.ExoCache = @{}
        }
    }

    It 'keeps the first label of the redirect, on port 443 under the global host' {
        InModuleScope Maester {
            ConvertTo-MtRegionalEndpoint -BaseUri 'https://ps.compliance.protection.outlook.com' -Location 'https://aus01b.ps.compliance.protection.outlook.com:446/adminapi/beta/x/InvokeCommand' |
                Should -Be 'https://aus01b.ps.compliance.protection.outlook.com'
            # Another domain in the redirect never moves the token off the global host's domain.
            ConvertTo-MtRegionalEndpoint -BaseUri 'https://ps.compliance.protection.outlook.com' -Location 'https://eur02.attacker.example/x' |
                Should -Be 'https://eur02.ps.compliance.protection.outlook.com'
            ConvertTo-MtRegionalEndpoint -BaseUri 'https://aus01b.ps.compliance.protection.outlook.com' -Location 'https://aus01b.ps.compliance.protection.outlook.com:446/x' |
                Should -BeNullOrEmpty
            ConvertTo-MtRegionalEndpoint -BaseUri 'https://ps.compliance.protection.outlook.com' -Location '/relative' | Should -BeNullOrEmpty
        }
    }

    It 'finds the regional host once, then sends every request there without following redirects' {
        Set-MtServiceToken -Service SecurityCompliance -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Resolve-MtComplianceEndpoint {
            $Connection.BaseUri = 'https://aus01b.ps.compliance.protection.outlook.com'
            $Connection.ResolveRegion = $false
        }
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{"value":[{"Name":"a"}]}' } }

        $null = Invoke-MtServiceCommand -Service SecurityCompliance -Command Get-DlpCompliancePolicy
        $null = Invoke-MtServiceCommand -Service SecurityCompliance -Command Get-Label

        Should -Invoke -ModuleName Maester Resolve-MtComplianceEndpoint -Times 1 -Exactly
        Should -Invoke -ModuleName Maester Invoke-WebRequest -Times 2 -Exactly -ParameterFilter {
            $Uri -like 'https://aus01b.ps.compliance.protection.outlook.com/adminapi/beta/*' -and $MaximumRedirection -eq 0 -and $TimeoutSec -gt 0
        }
    }

    It 'does not look for a regional host when the endpoint is given' {
        Set-MtServiceToken -Service SecurityCompliance -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com' -EndpointUri 'https://aus01b.ps.compliance.protection.outlook.com'
        Mock -ModuleName Maester Resolve-MtComplianceEndpoint { throw 'should not be called' }
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{"value":[]}' } }
        $null = Invoke-MtServiceCommand -Service SecurityCompliance -Command Get-Label
        Should -Invoke -ModuleName Maester Resolve-MtComplianceEndpoint -Times 0 -Exactly
    }
}

Describe 'Access tokens stay out of errors and reports' {
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
    }

    It 'throws a new error, without the request, when Invoke-WebRequest fails' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-WebRequest {
            $request = [System.Net.Http.HttpRequestMessage]::new('Post', 'https://outlook.office365.com/x')
            $null = $request.Headers.TryAddWithoutValidation('Authorization', 'Bearer eyJhbGciOiJub25lIn0.c2VjcmV0c2VjcmV0.sig')
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Operation is not valid due to the current state of the object.'), 'WebCmdletWebResponseException', 'InvalidOperation', $request))
        }
        $caught = $null
        try { Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-ArcConfig } catch { $caught = $_ }
        $caught | Should -Not -BeNullOrEmpty
        $caught.Exception.Message | Should -BeLike '*Get-ArcConfig*outlook.office365.com*'
        $caught.TargetObject | Should -Not -BeOfType [System.Net.Http.HttpRequestMessage]
        ($caught | Select-Object * | ConvertTo-Json -Depth 6 -WarningAction Ignore) | Should -Not -Match 'c2VjcmV0c2VjcmV0'
    }

    It 'fails on a redirect instead of following it' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 302; Headers = @{ Location = 'https://elsewhere.example:446/' }; Content = '' } }
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-ArcConfig } | Should -Throw '*does not follow redirects*'
    }

    It 'redacts bearer values and JSON Web Tokens from report text' {
        InModuleScope Maester {
            $text = '{"Authorization":"Bearer abc.def-ghi.jklmnopqrstuvwxyz","raw":"eyJhbGciOiJub25lIn0.eyJ0aWQiOiJ4In0.c2ln","Message":"keep me"}'
            $redacted = ConvertTo-MtRedactedSecret -Content $text
            $redacted | Should -Not -Match 'abc\.def'
            $redacted | Should -Not -Match 'eyJhbGci'
            $redacted | Should -Match 'keep me'
            $redacted | Should -Match 'Bearer \[redacted token\]'
        }
    }

    It 'redacts Markdown-escaped tokens and keeps prose about bearer tokens' {
        InModuleScope Maester {
            $escaped = ConvertTo-Json -InputObject 'token: eyJhbGci\_OiJub25lIn0.eyJ0aWQi\_OiJ4In0.c2\_ln end' -Compress
            ConvertTo-MtRedactedSecret -Content $escaped | Should -Not -Match 'eyJ'
            ($escaped | ConvertTo-MtRedactedSecret | ConvertFrom-Json) | Should -Match 'end$'
            ConvertTo-MtRedactedSecret -Content 'Session tokens are bearer tokens. Finding: Bearer token' |
                Should -Be 'Session tokens are bearer tokens. Finding: Bearer token'
        }
    }

    It 'reads the next page however deep the rows are' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        $script:pageCount = 0
        Mock -ModuleName Maester Invoke-WebRequest {
            $script:pageCount++
            $content = if ($script:pageCount -eq 1) {
                '{"value":[{"Name":"a","Conditions":{"a":{"b":{"c":{"d":{"e":1}}}}}}],"@odata.nextLink":"https://outlook.office365.com/adminapi/beta/x/InvokeCommand?$skiptoken=2"}'
            } else { '{"value":[{"Name":"b"}]}' }
            [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = $content }
        }
        (Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-TransportRule).Name | Should -Be @('a', 'b')
    }
}

Describe 'An answer that arrives broken' {
    BeforeEach {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Start-Sleep { }
        $script:sent = 0
    }

    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
    }

    It 'reads again when the answer <Name>' -ForEach @(
        @{ Name = 'cannot be decompressed'; Failure = [System.IO.InvalidDataException]::new('The archive entry was compressed using an unsupported compression method.') }
        @{ Name = 'is cut off'; Failure = [System.Net.Http.HttpIOException]::new('ResponseEnded', 'The response ended prematurely.') }
        @{ Name = 'never starts'; Failure = [System.Net.Http.HttpRequestException]::new('An error occurred while sending the request.', [System.Net.Http.HttpIOException]::new('ResponseEnded', 'The response ended prematurely.')) }
    ) {
        $script:failure = $Failure
        Mock -ModuleName Maester Invoke-WebRequest {
            $script:sent++
            if ($script:sent -eq 1) { throw $script:failure }
            [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{"value":[{"Name":"contoso.example"}]}' }
        }
        (Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-AcceptedDomain).Name | Should -Be 'contoso.example'
        $script:sent | Should -Be 2
    }

    It 'gives up after four attempts, with the reason' {
        Mock -ModuleName Maester Invoke-WebRequest { $script:sent++; throw [System.IO.InvalidDataException]::new('unsupported compression method') }
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-AcceptedDomain } | Should -Throw '*Get-AcceptedDomain*unsupported compression method*'
        $script:sent | Should -Be 4
    }

    It 'does not read again when <Name>' -ForEach @(
        @{ Name = 'the host cannot be reached'; Failure = [System.Net.Http.HttpRequestException]::new('Connection refused', [System.Net.Sockets.SocketException]::new(111)) }
        @{ Name = 'the request timed out'; Failure = [System.Threading.Tasks.TaskCanceledException]::new('Timeout', [System.IO.IOException]::new('Operation canceled')) }
    ) {
        $script:failure = $Failure
        Mock -ModuleName Maester Invoke-WebRequest { $script:sent++; throw $script:failure }
        { Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-AcceptedDomain } | Should -Throw
        $script:sent | Should -Be 1
    }

    It 'never sends a change twice' {
        Mock -ModuleName Maester Invoke-WebRequest { $script:sent++; throw [System.IO.InvalidDataException]::new('unsupported compression method') }
        {
            InModuleScope Maester { Invoke-MtServiceTransport -Connection $__MtSession.ServiceTokens['ExchangeOnline'] -Command New-TransportRule }
        } | Should -Throw '*New-TransportRule*'
        $script:sent | Should -Be 1
    }
}

Describe 'Test-MtOrcaMdoAvailable over REST' {
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
    }

    It 'is false when the service refuses the read, and fails the read on a server error' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        $script:refused = InModuleScope Maester { New-MtServiceError -Command Get-AtpPolicyForO365 -StatusCode 400 -Content '' }
        $script:serverError = InModuleScope Maester { New-MtServiceError -Command Get-AtpPolicyForO365 -StatusCode 503 -Content '' }
        Mock -ModuleName Maester Invoke-MtServiceTransport { throw $script:refused }
        InModuleScope Maester { Test-MtOrcaMdoAvailable } | Should -BeFalse
        InModuleScope Maester { $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
        Mock -ModuleName Maester Invoke-MtServiceTransport { throw $script:serverError }
        { InModuleScope Maester { Test-MtOrcaMdoAvailable } } | Should -Throw
    }
}

Describe 'REST reads and module fallback' {
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{}; $__MtSession.ExoCache = @{} }
    }

    It 'returns a copy of the cached pages with -Raw' {
        Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken) -Organization 'contoso.onmicrosoft.com'
        Mock -ModuleName Maester Invoke-MtServiceTransport { , @('{"value":[{"Name":"a"}]}') }
        $raw = Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-AcceptedDomain -Raw
        $raw[0] = '{"value":[]}'
        (Invoke-MtServiceCommand -Service ExchangeOnline -Command Get-AcceptedDomain).Name | Should -Be 'a'
    }

    It 'reads through the module, with a warning, when the REST token has expired' {
        New-Module -Name tmpEXO_rest_expired_mttest -ScriptBlock {
            function Get-ArcConfig { [PSCustomObject]@{ Identity = 'from module' } }
        } | Import-Module -Global -Force
        try {
            Set-MtServiceToken -Service ExchangeOnline -AccessToken (New-TestToken -Expires ([datetimeoffset]::UtcNow.AddHours(-1).ToUnixTimeSeconds())) -Organization 'contoso.onmicrosoft.com'
            (Get-MtExo -Request ArcConfig -WarningVariable warned -WarningAction SilentlyContinue).Identity | Should -Be 'from module'
            "$warned" | Should -Not -BeNullOrEmpty
        } finally {
            Remove-Module tmpEXO_rest_expired_mttest -Force
        }
    }
}
