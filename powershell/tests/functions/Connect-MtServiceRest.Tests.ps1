BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    # A token with only the claims Set-MtServiceToken reads. Fake tenant ID, never a real one.
    $claims = @{ tid = 'fa4efa4e-0000-0000-0000-000000000001'; exp = [datetimeoffset]::UtcNow.AddHours(1).ToUnixTimeSeconds() } | ConvertTo-Json -Compress
    $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($claims)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    $fakeToken = "eyJhbGciOiJub25lIn0.$payload.sig"

    # Stands in for Maester.Auth.MtTokenBroker and records each call.
    class MtFakeTokenBroker {
        static [System.Collections.Generic.List[object]] $Calls = [System.Collections.Generic.List[object]]::new()
        static [string] $Token

        static [hashtable] AcquireUserToken([string] $clientId, [string] $authority, [string[]] $scopes, [bool] $useDeviceCode, [string] $loginHint) {
            [MtFakeTokenBroker]::Calls.Add([pscustomobject]@{ Mode = 'User'; ClientId = $clientId; Authority = $authority; Scope = $scopes[0]; DeviceCode = $useDeviceCode })
            return @{ AccessToken = [MtFakeTokenBroker]::Token; Account = 'admin@contoso.example' }
        }

        static [hashtable] AcquireAppTokenWithCertificate([string] $clientId, [string] $authority, [string[]] $scopes, [System.Security.Cryptography.X509Certificates.X509Certificate2] $certificate) {
            [MtFakeTokenBroker]::Calls.Add([pscustomobject]@{ Mode = 'App'; ClientId = $clientId; Authority = $authority; Scope = $scopes[0] })
            return @{ AccessToken = [MtFakeTokenBroker]::Token; Account = '' }
        }
    }
    [MtFakeTokenBroker]::Token = $fakeToken
}

Describe 'Connect-MtServiceRest' {
    BeforeEach {
        [MtFakeTokenBroker]::Calls.Clear()
        Mock -ModuleName Maester Get-MtAuthBroker { [MtFakeTokenBroker] }
        Mock -ModuleName Maester Get-MtInitialDomain { 'contoso.onmicrosoft.com' }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-0000-0000-000000000001' } }
    }
    AfterEach {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{}; $__MtSession.ServiceCache = @{} }
    }

    It 'signs a user in with the modules'' public client IDs and the resource of each service' {
        $results = InModuleScope Maester { Connect-MtServiceRest -Service ExchangeOnline, SecurityCompliance, Teams -UseDeviceCode }
        $results.Status | Should -Be @('Connected', 'Connected', 'Connected')
        $calls = [MtFakeTokenBroker]::Calls
        $calls.ClientId | Should -Be @('fb78d390-0c51-40cd-8e17-fdbfab77341b', 'fb78d390-0c51-40cd-8e17-fdbfab77341b', '12128f48-ec9e-42f0-b203-ea49fb6af367')
        $calls.Scope | Should -Be @('https://outlook.office365.com/.default', 'https://ps.compliance.protection.outlook.com/.default', '48ac35b8-9aa8-4d74-927d-1f4a14a0b239/.default')
        $calls[0].Authority | Should -Be 'https://login.microsoftonline.com/organizations'
        $calls[0].DeviceCode | Should -BeTrue
        foreach ($service in 'ExchangeOnline', 'SecurityCompliance', 'Teams') { Test-MtConnection -Service $service | Should -BeTrue }
        InModuleScope Maester { $__MtSession.ServiceTokens['ExchangeOnline'].Organization | Should -Be 'contoso.onmicrosoft.com' }
        # The first Security & Compliance request finds the tenant's regional host.
        InModuleScope Maester { $__MtSession.ServiceTokens['SecurityCompliance'].ResolveRegion | Should -BeTrue }
    }

    It 'signs an app in with its certificate, in the tenant and cloud asked for' {
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]]@())
        $results = InModuleScope Maester -Parameters @{ Certificate = $certificate } {
            param($Certificate)
            Connect-MtServiceRest -Service ExchangeOnline -Environment O365USGovGCCHigh -TenantId 'fa4efa4e-0000-0000-0000-000000000001' -ClientId 'fa4efa4e-0000-0000-0000-0000000000c1' -Certificate $Certificate -Organization 'contoso.onmicrosoft.us'
        }
        $results.Status | Should -Be 'Connected'
        $call = [MtFakeTokenBroker]::Calls[0]
        $call.Mode | Should -Be 'App'
        $call.Authority | Should -Be 'https://login.microsoftonline.us/fa4efa4e-0000-0000-0000-000000000001'
        $call.Scope | Should -Be 'https://outlook.office365.us/.default'
    }

    It 'reports a failed service without stopping the others' {
        Mock -ModuleName Maester Get-MtInitialDomain { $null }
        $results = InModuleScope Maester { Connect-MtServiceRest -Service ExchangeOnline, Teams }
        $results[0].Status | Should -Be 'Failed'
        $results[0].Details | Should -BeLike '*initial domain*'
        $results[1].Status | Should -Be 'Connected'
    }

    It 'needs the client ID and tenant ID for an app' {
        { InModuleScope Maester { Connect-MtServiceRest -Service Teams -Certificate ([System.Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]]@())) } } |
            Should -Throw '*client ID*'
    }

    It 'forgets the earlier connection when the new sign-in fails' {
        InModuleScope Maester { $__MtSession.ServiceTokens = @{ ExchangeOnline = [pscustomobject]@{ Service = 'ExchangeOnline'; TenantId = 'old' } } }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-0000-0000-000000000099' } }
        $results = InModuleScope Maester { Connect-MtServiceRest -Service ExchangeOnline -UseDeviceCode }
        $results.Status | Should -Be 'Failed'
        InModuleScope Maester { $__MtSession.ServiceTokens.ContainsKey('ExchangeOnline') | Should -BeFalse }
    }

    It 'does not take the initial domain from a Graph connection to another tenant' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-0000-0000-000000000099' } }
        $results = InModuleScope Maester { Connect-MtServiceRest -Service ExchangeOnline -UseDeviceCode }
        $results.Status | Should -Be 'Failed'
        "$($results.Details)" | Should -Match 'RestOrganization'
        Should -Invoke -ModuleName Maester Get-MtInitialDomain -Times 0 -Exactly
    }

    It 'signs in to SharePoint Online on the admin host, with the PnP app when given' {
        $results = InModuleScope Maester { Connect-MtServiceRest -Service SharePointOnline -UseDeviceCode }
        $results.Status | Should -Be 'Connected'
        [MtFakeTokenBroker]::Calls[0].ClientId | Should -Be '9bc3ab49-b65d-410a-85ad-de819febfddc'
        [MtFakeTokenBroker]::Calls[0].Scope | Should -Be 'https://contoso-admin.sharepoint.com/.default'
        Test-MtConnection -Service SharePointOnline | Should -BeTrue

        [MtFakeTokenBroker]::Calls.Clear()
        $results = InModuleScope Maester { Connect-MtServiceRest -Service SharePointOnline -SharePointClientId 'fa4efa4e-0000-0000-0000-0000000000c2' -SharePointAdminUrl 'https://fabrikam-admin.sharepoint.com' }
        $results.Status | Should -Be 'Connected'
        [MtFakeTokenBroker]::Calls[0].ClientId | Should -Be 'fa4efa4e-0000-0000-0000-0000000000c2'
        [MtFakeTokenBroker]::Calls[0].Scope | Should -Be 'https://fabrikam-admin.sharepoint.com/.default'
        InModuleScope Maester { $__MtSession.ServiceTokens['SharePointOnline'].BaseUri | Should -Be 'https://fabrikam-admin.sharepoint.com' }
    }

    It 'finds the SharePoint admin host from Graph when -TenantId names the tenant by a domain' {
        $results = InModuleScope Maester { Connect-MtServiceRest -Service SharePointOnline -TenantId 'contoso.onmicrosoft.com' -UseDeviceCode }
        $results.Status | Should -Be 'Connected'
        [MtFakeTokenBroker]::Calls[0].Scope | Should -Be 'https://contoso-admin.sharepoint.com/.default'
    }

    It 'fails SharePoint Online when the sign-in is for another tenant than Graph''s admin host' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-0000-0000-000000000099' } }
        $results = InModuleScope Maester { Connect-MtServiceRest -Service SharePointOnline -UseDeviceCode }
        $results.Status | Should -Be 'Failed'
        "$($results.Details)" | Should -Match 'SharePointAdminUrl'
        InModuleScope Maester { $__MtSession.ServiceTokens.ContainsKey('SharePointOnline') | Should -BeFalse }
    }
}

Describe 'Get-MtAuthBroker' {
    It 'loads MSAL into a load context of its own' {
        $broker = InModuleScope Maester { Get-MtAuthBroker }
        $broker.FullName | Should -Be 'Maester.Auth.MtTokenBroker'
        [System.Runtime.Loader.AssemblyLoadContext]::GetLoadContext($broker.Assembly).Name | Should -Be 'Maester.Auth'
    }

}
