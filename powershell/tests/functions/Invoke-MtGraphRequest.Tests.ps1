BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'Invoke-MtGraphRequest' {
    BeforeEach {
        InModuleScope Maester {
            $__MtSession.GraphCache = @{}
            $__MtSession.GraphBaseUri = $null
        }
        # The environment the mocked Graph context reports. Tests reassign it to simulate a
        # context switch inside one PowerShell session.
        $script:MtTestEnvironment = 'Global'

        Mock Get-MgContext -ModuleName Maester { @{ Environment = $script:MtTestEnvironment; TenantId = 'contoso-tenant' } }
        Mock Get-MgEnvironment -ModuleName Maester {
            switch ($Name) {
                'China' { @{ GraphEndpoint = 'https://microsoftgraph.chinacloudapi.cn/' } }
                'USGov' { @{ GraphEndpoint = 'https://graph.microsoft.us/' } }
                # A custom environment whose endpoint carries a path of its own, as a reverse proxy
                # in front of Graph does. Registered with and without a trailing slash.
                'Proxy' { @{ GraphEndpoint = 'https://proxy.contoso.com/graph/' } }
                'ProxyNoSlash' { @{ GraphEndpoint = 'https://proxy.contoso.com/graph' } }
                'ProxyPort' { @{ GraphEndpoint = 'https://proxy.contoso.com:8443/graph/' } }
                default { @{ GraphEndpoint = 'https://graph.microsoft.com/' } }
            }
        }
        Mock Invoke-MgGraphRequest -ModuleName Maester { @{ value = @(@{ id = 'from-graph' }) } }
    }

    AfterEach {
        Remove-Variable -Name MtTestEnvironment -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name MtTestTenant -Scope Script -ErrorAction SilentlyContinue
    }

    It 'Does not mutate cached PSObject response items when adding @odata.context' {
        Mock Invoke-MgGraphRequest -ModuleName Maester {
            [pscustomobject]@{
                '@odata.context' = 'https://graph.microsoft.com/v1.0/$metadata#subscribedSkus'
                value = @([pscustomobject]@{ id = 'sku' })
            }
        }
        InModuleScope Maester {
            $item = Invoke-MtGraphRequest -RelativeUri 'subscribedSkus' -ErrorAction Stop
            $raw = Invoke-MtGraphRequest -RelativeUri 'subscribedSkus' -DisablePaging -ErrorAction Stop
            $item.'@odata.context' | Should -Be 'https://graph.microsoft.com/v1.0/$metadata#subscribedSkus/$entity'
            $raw.value[0].PSObject.Properties.Match('@odata.context').Count | Should -Be 0
        }
        Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
    }

    It 'Does not mutate cached Hashtable response items when adding @odata.context' {
        Mock Invoke-MgGraphRequest -ModuleName Maester {
            [pscustomobject]@{
                '@odata.context' = 'https://graph.microsoft.com/v1.0/$metadata#subscribedSkus'
                value = @(@{ id = 'sku' })
            }
        }
        InModuleScope Maester {
            $item = Invoke-MtGraphRequest -RelativeUri 'subscribedSkus' -ErrorAction Stop
            $raw = Invoke-MtGraphRequest -RelativeUri 'subscribedSkus' -DisablePaging -ErrorAction Stop
            $item.'@odata.context' | Should -Be 'https://graph.microsoft.com/v1.0/$metadata#subscribedSkus/$entity'
            $raw.value[0].ContainsKey('@odata.context') | Should -BeFalse
        }
        Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
    }

    It 'Does not add generated filters to the caller query parameter hashtable' {
        InModuleScope Maester {
            $parameters = @{ '$expand' = 'manager' }
            $null = Invoke-MtGraphRequest -RelativeUri 'users' -QueryParameters $parameters `
                -Filter "displayName eq 'Alex'" -DisablePaging
            $parameters.Keys | Should -Contain '$expand'
            $parameters.ContainsKey('$filter') | Should -BeFalse
        }
    }

    Context 'Endpoint selection' {
        It 'Sends a relative uri so Microsoft Graph PowerShell routes it to the connected environment' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'v1.0/users'
            }
        }

        It 'Keeps the uri relative in <Environment> so no endpoint is hardcoded into the request' -ForEach @(
            @{ Environment = 'China' }
            @{ Environment = 'USGov' }
        ) {
            $script:MtTestEnvironment = $Environment
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'v1.0/users'
            }
        }

        It 'Honors an explicit -GraphBaseUri as an absolute endpoint override' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -GraphBaseUri 'https://microsoftgraph.chinacloudapi.cn/' -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://microsoftgraph.chinacloudapi.cn/v1.0/users'
            }
        }

        It 'Resolves the endpoint on every call instead of reusing the session value' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            $script:MtTestEnvironment = 'China'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'groups' -DisablePaging }
            InModuleScope Maester {
                $__MtSession.GraphBaseUri.AbsoluteUri | Should -Be 'https://microsoftgraph.chinacloudapi.cn/'
            }
        }
    }

    Context 'No Graph connection' {
        It 'Fails with a clear message when there is no Graph context' {
            Mock Get-MgContext -ModuleName Maester { $null }
            InModuleScope Maester {
                { Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging } |
                    Should -Throw '*No active Microsoft Graph context*'
            }
            Should -Not -Invoke Invoke-MgGraphRequest -ModuleName Maester
        }

        It 'Fails with the same message when the context carries no environment' {
            Mock Get-MgContext -ModuleName Maester { @{ Environment = '' } }
            InModuleScope Maester {
                { Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging } |
                    Should -Throw "*Connect-Maester*"
            }
        }

        It 'Fails with a clear message when the environment is unknown to the SDK' {
            # Get-MgEnvironment answers an unknown name with $null and writes no error
            # (measured against Microsoft.Graph.Authentication 2.41.2). Without the check this
            # surfaced as "You cannot call a method on a null-valued expression" from the base
            # uri normalisation, which names neither the environment nor the cause.
            Mock Get-MgEnvironment -ModuleName Maester { $null }
            $script:MtTestEnvironment = 'NoSuchEnvironment'
            InModuleScope Maester {
                { Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging } |
                    Should -Throw "*environment 'NoSuchEnvironment' has no known Graph endpoint*"
            }
            Should -Not -Invoke Invoke-MgGraphRequest -ModuleName Maester
        }

        It 'Fails the same way when the environment is known but carries no endpoint' {
            # Add-MgEnvironment can register a name whose GraphEndpoint is empty. The object is
            # not null, so a null check on the object alone would let this through.
            Mock Get-MgEnvironment -ModuleName Maester { @{ GraphEndpoint = '' } }
            $script:MtTestEnvironment = 'EndpointlessEnvironment'
            InModuleScope Maester {
                { Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging } |
                    Should -Throw '*has no known Graph endpoint*'
            }
            Should -Not -Invoke Invoke-MgGraphRequest -ModuleName Maester
        }

        It 'Still works without a Graph context when -GraphBaseUri is supplied' {
            Mock Get-MgContext -ModuleName Maester { $null }
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -GraphBaseUri 'https://graph.microsoft.us/' -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://graph.microsoft.us/v1.0/users'
            }
        }
    }

    Context 'Cache keys' {
        It 'Qualifies the cache key with the resolved endpoint' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_{contoso-tenant}'
            }
        }

        It 'Does not serve a cached response from a different Graph environment' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly

            # Same relative uri, different environment: this must reach Graph again.
            $script:MtTestEnvironment = 'China'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly

            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_{contoso-tenant}'
                $__MtSession.GraphCache.Keys | Should -Contain 'https://microsoftgraph.chinacloudapi.cn/v1.0/users_{contoso-tenant}'
            }
        }

        It 'Still serves a second identical request from cache within one environment' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
        }

        It 'Includes query parameters in the cache key' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -Select 'displayName' -DisablePaging }
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users?$select=displayName_{contoso-tenant}'
            }
        }

        It 'Caches a Hashtable response apart from the PSObject response for the same uri' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Hashtable -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Hashtable -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_{contoso-tenant}'
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_[Hashtable]_{contoso-tenant}'
            }
        }

        It 'Does not serve a cached response from a different tenant' {
            $script:MtTestTenant = 'tenant-a'
            Mock Get-MgContext -ModuleName Maester { @{ Environment = 'Global'; TenantId = $script:MtTestTenant } }
            # PSObject, matching Invoke-MgGraphRequest -OutputType PSObject: Format-Result unrolls
            # 'value' through PSObject properties, which a hashtable does not expose.
            Mock Invoke-MgGraphRequest -ModuleName Maester { [pscustomobject] @{ value = @([pscustomobject] @{ id = $script:MtTestTenant }) } }

            $first = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'organization' })
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly

            # Same request, same cloud, second tenant: this must reach Graph again.
            $script:MtTestTenant = 'tenant-b'
            $second = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'organization' })
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly

            $first.id | Should -Be 'tenant-a'
            $second.id | Should -Be 'tenant-b'
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/organization_{tenant-a}'
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/organization_{tenant-b}'
            }
        }

        It 'Keeps each tenant warm instead of discarding the other tenant on a switch' {
            $script:MtTestTenant = 'tenant-a'
            Mock Get-MgContext -ModuleName Maester { @{ Environment = 'Global'; TenantId = $script:MtTestTenant } }

            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'organization' -DisablePaging }
            $script:MtTestTenant = 'tenant-b'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'organization' -DisablePaging }
            $script:MtTestTenant = 'tenant-a'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'organization' -DisablePaging }

            # Three requests, two tenants: coming back to the first one is still a cache hit.
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly
        }

        It 'Carries the tenant on an explicit -GraphBaseUri as well' {
            # An endpoint override replaces the endpoint, not the tenant the connection is to.
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -GraphBaseUri 'https://microsoftgraph.chinacloudapi.cn/' -DisablePaging
                $__MtSession.GraphCache.Keys | Should -Contain 'https://microsoftgraph.chinacloudapi.cn/v1.0/users_{contoso-tenant}'
            }
        }

        It 'Leaves the request url readable for the affected-object inventory' {
            # Get-MtAffectedObjectFromCache reads a cache key up to its first "_[" or "_{" to recover
            # the request url. A tenant prefix would leave every Graph entry unmatched and drop it
            # from the report's affected objects; a suffix keeps it readable.
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId '11111111-1111-1111-1111-111111111111' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId '22222222-2222-2222-2222-222222222222' -OutputType Hashtable -DisablePaging
            }
            $objects = InModuleScope Maester { Get-MtAffectedObjectFromCache }
            @($objects | Where-Object { $_.Type -eq 'User' }).Id |
                Should -Be @('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222')
        }
    }

    Context 'Methods' {
        It 'Sends a POST with a relative uri and keys the cache by endpoint and body' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'security/runHuntingQuery' -Method POST -Body '{"Query":"DeviceInfo"}' -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Uri -eq 'v1.0/security/runHuntingQuery'
            }
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/security/runHuntingQuery_{contoso-tenant}_{"Query":"DeviceInfo"}'
            }
        }
    }

    Context 'Unknown enum members' {
        It 'Sends no Prefer header by default' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                -not $Headers.Contains('Prefer') -and $Headers['ConsistencyLevel'] -eq 'eventual'
            }
        }

        It 'Sends the Prefer header on the first request and on every next page' {
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'v1.0/users' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page1' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page2' }) }
            }
            $result = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -IncludeUnknownEnumMembers }

            @($result).id | Should -Be @('page1', 'page2')
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly -ParameterFilter {
                $Headers['Prefer'] -eq 'include-unknown-enum-members' -and $Headers['ConsistencyLevel'] -eq 'eventual'
            }
        }

        It 'Caches the response apart from a request without the header and serves it from cache' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -IncludeUnknownEnumMembers -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -IncludeUnknownEnumMembers -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 2 -Exactly
            InModuleScope Maester {
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_{contoso-tenant}'
                $__MtSession.GraphCache.Keys | Should -Contain 'https://graph.microsoft.com/v1.0/users_[IncludeUnknownEnumMembers]_{contoso-tenant}'
            }
        }
    }

    Context 'Paging' {
        It 'Follows an absolute @odata.nextLink unchanged' {
            # Return PSObject, matching Invoke-MgGraphRequest -OutputType PSObject: Format-Result
            # unrolls 'value' through PSObject properties, which a hashtable does not expose.
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'v1.0/users' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page1' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page2' }) }
            }
            $result = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' }
            @($result).Count | Should -Be 2
            @($result).id | Should -Be @('page1', 'page2')
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc'
            }
        }

        It 'Caches the consolidated result under the original uri and nothing else' {
            # The paging loop reads each page with the cache off, because a skip token is not always
            # unique and a cached page can send the loop round again. Only the consolidated result
            # belongs in the cache, under the key of the request the caller made.
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'v1.0/users' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page1' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=t1' }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=t1' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page2' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=t2' }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=t2' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'page3' }) }
            }
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' }

            InModuleScope Maester {
                @($__MtSession.GraphCache.Keys) | Should -Be @('https://graph.microsoft.com/v1.0/users_{contoso-tenant}')
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/users_{contoso-tenant}'].value).id |
                    Should -Be @('page1', 'page2', 'page3')
            }
        }
    }

    Context 'Batching' {
        It 'Sends the Prefer header on each request in a batch with -IncludeUnknownEnumMembers' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(
                        @{ id = 0; body = @{ value = @(@{ id = 'a' }) } }
                        @{ id = 1; body = @{ value = @(@{ id = 'b' }) } }
                    )
                }
            }
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users', 'groups' -IncludeUnknownEnumMembers -DisablePaging }

            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            $requests.headers.Prefer | Should -Be @('include-unknown-enum-members', 'include-unknown-enum-members')
        }

        It 'Posts to a relative $batch endpoint with endpoint free request urls' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(
                        @{ id = 0; body = @{ value = @(@{ id = 'a' }) } }
                        @{ id = 1; body = @{ value = @(@{ id = 'b' }) } }
                    )
                }
            }
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users', 'groups' -DisablePaging }

            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Uri -eq 'v1.0/$batch'
            }
            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            $requests.url | Should -Be @('users', 'groups')
            # No request url may carry an absolute endpoint, or batching would pin a cloud.
            foreach ($url in $requests.url) { $url | Should -Not -Match '^https?://' }
        }

        It 'Caches a paged response in a batch under its own uri, not the last request in the batch' {
            # The responses are completed after the loop that builds the requests has ended, so the
            # only uri still in scope is the last one. A paged response used to be cached under it,
            # which served one request's objects to another.
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                @{ responses = @(
                        @{ id = '0'; status = 200; body = [pscustomobject] @{ value = @([pscustomobject] @{ id = 'user1' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } }
                        @{ id = '1'; status = 200; body = [pscustomobject] @{ value = @([pscustomobject] @{ id = 'group1' }) } }
                    )
                }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'user2' }) }
            }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users', 'groups' })

            $result.id | Should -Be @('user1', 'user2', 'group1')
            InModuleScope Maester {
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/users_{contoso-tenant}'].value).id |
                    Should -Be @('user1', 'user2')
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/groups_{contoso-tenant}'].value).id |
                    Should -Be @('group1')
            }
        }

        It 'Caches a paged response in a batch under the uri of the object it was read for' {
            # Same defect with -UniqueId: the key must name the object the response describes.
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                @{ responses = @(
                        @{ id = '0'; status = 200; body = [pscustomobject] @{ value = @([pscustomobject] @{ id = 'a-page1' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users/a/memberOf?$skiptoken=abc' } }
                        @{ id = '1'; status = 200; body = [pscustomobject] @{ value = @([pscustomobject] @{ id = 'b-only' }) } }
                    )
                }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users/a/memberOf?$skiptoken=abc' } {
                [pscustomobject] @{ value = @([pscustomobject] @{ id = 'a-page2' }) }
            }
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' }

            InModuleScope Maester {
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/users/a_{contoso-tenant}'].value).id |
                    Should -Be @('a-page1', 'a-page2')
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/users/b_{contoso-tenant}'].value).id |
                    Should -Be @('b-only')
            }
        }

        It 'Skips a request in a batch that returns 404 and returns the rest' {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                @{ responses = @(
                        @{ id = '0'; status = 200; body = @{ id = 'a' } }
                        @{ id = '1'; status = 404; body = @{ error = @{ code = 'Request_ResourceNotFound'; message = 'Not found.' } } }
                    )
                }
            }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'gone' -DisablePaging })

            $result.Count | Should -Be 1
            $result[0].id | Should -Be 'a'
        }

        It 'Throws when a request in a batch fails with <Status>' -ForEach @(
            @{ Status = 403; Code = 'Authorization_RequestDenied'; Category = 'PermissionDenied' }
            @{ Status = 400; Code = 'BadRequest'; Category = 'InvalidResult' }
        ) {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                @{ responses = @(
                        @{ id = '0'; status = 200; body = @{ id = 'a' } }
                        @{ id = '1'; status = $Status; body = @{ error = @{ code = $Code; message = 'Denied.' } } }
                    )
                }
            }
            $thrown = $null
            try { InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging } } catch { $thrown = $_ }

            $thrown | Should -Not -BeNullOrEmpty
            $thrown.FullyQualifiedErrorId | Should -BeLike 'MtGraphBatchRequestFailed*'
            $thrown.CategoryInfo.Category | Should -Be $Category
            $thrown.Exception.Message | Should -BeLike "*'users/b'*status $Status ($Code)*"
        }

        It 'Sends a throttled request again after the Retry-After wait' {
            $script:MtBatchBodies = [System.Collections.Generic.List[string]]::new()
            Mock Start-Sleep -ModuleName Maester { }
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBodies.Add($Body)
                if ($script:MtBatchBodies.Count -eq 1) {
                    @{ responses = @(
                            @{ id = '0'; status = 200; body = @{ id = 'a' } }
                            @{ id = '1'; status = 429; headers = @{ 'Retry-After' = '7' }; body = @{ error = @{ code = 'TooManyRequests' } } }
                        )
                    }
                } else {
                    @{ responses = @(@{ id = '1'; status = 200; body = @{ id = 'b' } }) }
                }
            }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging })

            $result.id | Should -Be @('a', 'b')
            $script:MtBatchBodies.Count | Should -Be 2
            # Only the throttled request is sent again.
            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be 'users/b'
            Should -Invoke Start-Sleep -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Seconds -eq 7 }
        }

        It 'Backs off when a throttled request has no Retry-After header' {
            $script:MtBatchCalls = 0
            Mock Start-Sleep -ModuleName Maester { }
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchCalls++
                $status = if ($script:MtBatchCalls -eq 1) { 503 } else { 200 }
                @{ responses = @(
                        @{ id = '0'; status = 200; body = @{ id = 'a' } }
                        @{ id = '1'; status = $status; body = @{ id = 'b' } }
                    ) | Where-Object { $script:MtBatchCalls -eq 1 -or $_.id -eq '1' }
                }
            }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging })

            $result.id | Should -Be @('a', 'b')
            Should -Invoke Start-Sleep -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Seconds -eq 2 }
        }

        It 'Throws when a request is still throttled after the last attempt' {
            Mock Start-Sleep -ModuleName Maester { }
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                @{ responses = @(
                        @{ id = '0'; status = 200; body = @{ id = 'a' } }
                        @{ id = '1'; status = 429; headers = @{ 'Retry-After' = '120' }; body = @{ error = @{ code = 'TooManyRequests'; message = 'Slow down.' } } }
                    ) | Where-Object { $_.id -eq '1' -or $Body -match 'users/a' }
                }
            }
            $thrown = $null
            try { InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging } } catch { $thrown = $_ }

            $thrown.CategoryInfo.Category | Should -Be 'LimitsExceeded'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 4 -Exactly
            # A long Retry-After is capped.
            Should -Invoke Start-Sleep -ModuleName Maester -Times 3 -Exactly -ParameterFilter { $Seconds -eq 60 }
        }

        It 'Sends a request again when Graph leaves it out of its answer' {
            $script:MtBatchBodies = [System.Collections.Generic.List[string]]::new()
            Mock Start-Sleep -ModuleName Maester { }
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBodies.Add($Body)
                if ($script:MtBatchBodies.Count -eq 1) {
                    @{ responses = @(@{ id = '0'; status = 200; body = @{ id = 'a' } }) }
                } else {
                    @{ responses = @(@{ id = '1'; status = 200; body = @{ id = 'b' } }) }
                }
            }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging })

            $result.id | Should -Be @('a', 'b')
            $script:MtBatchBodies.Count | Should -Be 2
            # Only the request without an answer is sent again.
            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be 'users/b'
            Should -Invoke Start-Sleep -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Seconds -eq 2 }
        }

        It 'Throws when Graph never answers a request, and does not return nothing for it' {
            Mock Start-Sleep -ModuleName Maester { }
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                @{ responses = @(@{ id = '0'; status = 200; body = @{ id = 'a' } }) | Where-Object { $Body -match 'users/a' } }
            }
            $thrown = $null
            try { InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a', 'b' -DisablePaging } } catch { $thrown = $_ }

            $thrown.FullyQualifiedErrorId | Should -Match '^MtGraphBatchRequestNotAnswered'
            $thrown.Exception.Message | Should -Match "no response for 'users/b'"
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 4 -Exactly
        }
    }

    Context 'Batching and the cache' {
        BeforeEach {
            # Answers a batch with one object per request, named after the last segment of its url, and keeps
            # every batch body so a test can see which requests were sent. An id in $script:MtBatchMissing
            # is answered with 404.
            $script:MtBatchBodies = [System.Collections.Generic.List[string]]::new()
            $script:MtBatchMissing = @()
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                $script:MtBatchBodies.Add($Body)
                $responses = foreach ($request in ($Body | ConvertFrom-Json).requests) {
                    $name = ($request.url -split '/')[-1]
                    if ($name -in $script:MtBatchMissing) {
                        [pscustomobject] @{ id = [string]$request.id; status = 404; body = [pscustomobject] @{ error = [pscustomobject] @{ code = 'Request_ResourceNotFound'; message = "Resource '$name' does not exist." } } }
                    } else {
                        [pscustomobject] @{ id = [string]$request.id; status = 200; body = [pscustomobject] @{ id = $name; source = 'batch' } }
                    }
                }
                [pscustomobject] @{ responses = @($responses) }
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'GET' } {
                [pscustomobject] @{ id = ("$Uri" -split '/')[-1]; source = 'single' }
            }
        }

        AfterEach {
            Remove-Variable -Name MtBatchBodies, MtBatchMissing -Scope Script -ErrorAction SilentlyContinue
        }

        It 'Answers the same batch from the cache the second time' {
            $first = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b', 'c' })
            $second = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b', 'c' })

            $first.id | Should -Be @('a', 'b', 'c')
            $second.id | Should -Be @('a', 'b', 'c')
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
        }

        It 'Sends only the requests the cache cannot answer, and returns the results in the order asked' {
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'b', 'd' }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b', 'c', 'd', 'e' })

            $result.id | Should -Be @('a', 'b', 'c', 'd', 'e')
            $script:MtBatchBodies.Count | Should -Be 2
            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be @('groups/a', 'groups/c', 'groups/e')
        }

        It 'Answers a batch from a response a single request cached' {
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups/a' }
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b' })

            $result.source | Should -Be @('single', 'batch')
            ($script:MtBatchBodies[0] | ConvertFrom-Json).requests.url | Should -Be @('groups/b')
        }

        It 'Answers a single request from a response a batch cached' {
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b' }
            $result = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups/b' }

            $result.source | Should -Be 'batch'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 0 -Exactly -ParameterFilter { $Method -eq 'GET' }
        }

        It 'Does not ask again for an object a batch found missing' {
            $script:MtBatchMissing = @('gone')
            $first = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone', 'b' })
            $second = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'gone', 'c' })

            $first.id | Should -Be @('a', 'b')
            $second.id | Should -Be @('c')
            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be @('groups/c')
        }

        It 'Throws a not found error for a single request for an object a batch found missing' {
            $script:MtBatchMissing = @('gone')
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' }
            $thrown = $null
            try { InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups/gone' } } catch { $thrown = $_ }

            $thrown | Should -Not -BeNullOrEmpty
            $thrown.TargetObject | Should -Be 'groups/gone'
            InModuleScope Maester -Parameters @{ thrown = $thrown } { Test-MtGraphNotFoundError -ErrorRecord $thrown } | Should -BeTrue
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 0 -Exactly -ParameterFilter { $Method -eq 'GET' }
        }

        It 'Throws that error in the shape of the Graph SDK, so checks that look for a 404 still find it' {
            # Checks tell a missing object apart by the status code of the response, by the exception message
            # and by the error text. Each of these must give the answer it gives for an error from Graph.
            $script:MtBatchMissing = @('gone')
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' }
            $thrown = $null
            $graphError = $null
            try {
                Invoke-MtGraphRequest -RelativeUri 'groups/gone' -ErrorVariable graphError -ErrorAction SilentlyContinue | Out-Null
            } catch { $thrown = $_ }

            $thrown | Should -Not -BeNullOrEmpty
            # $_.Exception.Response.StatusCode -eq 'NotFound' (MT.1092), or its number.
            $thrown.Exception.Response.StatusCode | Should -Be 'NotFound'
            $thrown.Exception.Response.StatusCode.value__ | Should -Be 404
            # $_.Exception.Message -like '*not found*' (MT.1109).
            $thrown.Exception.Message | Should -BeLike '*not found*'
            # $errorVariable.Message -match '404 Not Found' (MT.1038, MT.1066).
            [bool]($graphError.Message -match '404 Not Found') | Should -BeTrue
            # The Graph error code stays readable.
            $thrown.ErrorDetails.Message | Should -BeLike '*Request_ResourceNotFound*'
        }

        It 'Gives a check the same answer for a remembered 404 as for the first one' {
            # A single request that Graph answers with 404, as the Graph SDK throws it.
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'GET' } {
                $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)
                $exception = [Microsoft.Graph.PowerShell.Authentication.Helpers.HttpResponseException]::new('Response status code does not indicate success: NotFound (Not Found).', $response)
                $record = [System.Management.Automation.ErrorRecord]::new($exception, 'InvokeGraphHttpResponseException', [System.Management.Automation.ErrorCategory]::InvalidOperation, $null)
                $record.ErrorDetails = [System.Management.Automation.ErrorDetails]::new("GET $Uri`nHTTP/2.0 404 Not Found`n`n{`"error`":{`"code`":`"Request_ResourceNotFound`"}}")
                throw $record
            }

            $seen = foreach ($attempt in 1, 2) {
                $thrown = $null
                $graphError = $null
                try {
                    Invoke-MtGraphRequest -RelativeUri 'groups/gone' -ErrorVariable graphError -ErrorAction SilentlyContinue | Out-Null
                } catch { $thrown = $_ }
                [pscustomobject] @{
                    StatusCode    = "$($thrown.Exception.Response.StatusCode)"
                    MessageLike   = $thrown.Exception.Message -like '*not found*'
                    VariableMatch = [bool]($graphError.Message -match '404 Not Found')
                }
            }

            $seen[0].StatusCode | Should -Be 'NotFound'
            $seen[0].MessageLike | Should -BeTrue
            $seen[0].VariableMatch | Should -BeTrue
            $seen[1].StatusCode | Should -Be $seen[0].StatusCode
            $seen[1].MessageLike | Should -Be $seen[0].MessageLike
            $seen[1].VariableMatch | Should -Be $seen[0].VariableMatch
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Method -eq 'GET' }
        }

        It 'Asks Graph for every request with -DisableCache, and caches nothing' {
            $script:MtBatchMissing = @('gone')
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' -DisableCache }
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' -DisableCache }

            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be @('groups/a', 'groups/gone')
            InModuleScope Maester {
                $__MtSession.GraphCache.Count | Should -Be 0
                (Get-MtGraphNotFoundCache).Count | Should -Be 0
            }
        }

        It 'Forgets the objects it found missing when the cache is cleared' {
            $script:MtBatchMissing = @('gone')
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' }
            InModuleScope Maester { Clear-MtGraphCache }
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' }

            ($script:MtBatchBodies[1] | ConvertFrom-Json).requests.url | Should -Be @('groups/a', 'groups/gone')
        }

        It 'Does not serve an object found missing in one tenant to another tenant' {
            $script:MtTestTenant = 'contoso-tenant'
            Mock Get-MgContext -ModuleName Maester { @{ Environment = 'Global'; TenantId = $script:MtTestTenant } }
            $script:MtBatchMissing = @('gone')
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' }
            $script:MtTestTenant = 'fabrikam-tenant'
            $script:MtBatchMissing = @()
            $result = @(InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' })

            $result.id | Should -Be @('a', 'gone')
        }

        It 'Returns the results before a failed request, then throws' {
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                [pscustomobject] @{ responses = @(
                        [pscustomobject] @{ id = '0'; status = 403; body = [pscustomobject] @{ error = [pscustomobject] @{ code = 'Authorization_RequestDenied'; message = 'Denied.' } } }
                    )
                }
            }
            $null = InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups/a' }
            $result = [System.Collections.Generic.List[object]]::new()
            $thrown = $null
            try {
                InModuleScope Maester { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'denied' } | ForEach-Object { $result.Add($_) }
            } catch { $thrown = $_ }

            $result.id | Should -Be @('a')
            $thrown.FullyQualifiedErrorId | Should -BeLike 'MtGraphBatchRequestFailed*'
            # A failure is not remembered: the next call asks Graph again.
            InModuleScope Maester { (Get-MtGraphNotFoundCache).Count | Should -Be 0 }
        }
    }

    Context 'Endpoint resolution' {
        It 'Resolves the context and the endpoint on every call, so neither can go stale' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'groups' -DisablePaging
                $null = Invoke-MtGraphRequest -RelativeUri 'applications' -DisablePaging
            }
            # Both are read per call. The context is what makes a mid-session switch visible,
            # and the endpoint is what makes a change to an existing environment visible.
            Should -Invoke Get-MgContext -ModuleName Maester -Times 3 -Exactly
            Should -Invoke Get-MgEnvironment -ModuleName Maester -Times 3 -Exactly
        }

        It 'Picks up an endpoint changed under the same environment name' {
            # Add-MgEnvironment and Set-MgEnvironment can change the endpoint of an existing
            # name. Resolving per call is what keeps the next request, and the absolute cache
            # key it is stored under, on the new endpoint instead of the previous one.
            $script:MtTestEndpoint = 'https://graph.microsoft.com/'
            Mock Get-MgEnvironment -ModuleName Maester { @{ GraphEndpoint = $script:MtTestEndpoint } }

            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            InModuleScope Maester { $__MtSession.GraphBaseUri.AbsoluteUri | Should -Be 'https://graph.microsoft.com/' }

            $script:MtTestEndpoint = 'https://graph.microsoft.us/'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            InModuleScope Maester {
                $__MtSession.GraphBaseUri.AbsoluteUri | Should -Be 'https://graph.microsoft.us/'
                # The response is keyed per endpoint, so the second request is not answered
                # from the first endpoint's entry.
                @($__MtSession.GraphCache.Keys) | Should -Contain 'https://graph.microsoft.us/v1.0/users_{contoso-tenant}'
            }
        }

        It 'Looks the endpoint up again when the context moves to another environment' {
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            $script:MtTestEnvironment = 'USGov'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Get-MgEnvironment -ModuleName Maester -Times 2 -Exactly
            InModuleScope Maester {
                $__MtSession.GraphBaseUri.AbsoluteUri | Should -Be 'https://graph.microsoft.us/'
            }
        }

        It 'Does not look the endpoint up at all when the caller overrides it' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -GraphBaseUri 'https://graph.microsoft.us/' -DisablePaging
            }
            Should -Not -Invoke Get-MgEnvironment -ModuleName Maester
        }
    }

    Context 'Base uri with a path of its own' {
        # A -GraphBaseUri can carry a path, for example a reverse proxy in front of Graph. The base
        # and the api version then have to come off the subrequest urls together.
        It 'Keeps the path in the absolute transport uri of a single request' {
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -GraphBaseUri 'https://proxy.contoso.com/graph/' -DisablePaging
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://proxy.contoso.com/graph/v1.0/users'
            }
        }

        It 'Strips the base path and the api version from batch subrequest urls' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(
                        @{ id = 0; body = @{ value = @(@{ id = 'a' }) } }
                        @{ id = 1; body = @{ value = @(@{ id = 'b' }) } }
                    )
                }
            }
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users', 'groups' -GraphBaseUri 'https://proxy.contoso.com/graph/' -DisablePaging
            }

            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Uri -eq 'https://proxy.contoso.com/graph/v1.0/$batch'
            }
            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            # Not 'graph/v1.0/users': the batch itself already posts to the versioned base.
            $requests.url | Should -Be @('users', 'groups')
        }

        It 'Strips the base path when the base uri has no trailing slash' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(@{ id = 0; body = @{ value = @() } }, @{ id = 1; body = @{ value = @() } }) }
            }
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users', 'groups' -GraphBaseUri 'https://proxy.contoso.com/graph' -DisablePaging
            }
            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            $requests.url | Should -Be @('users', 'groups')
        }

        It 'Sends an absolute uri when the environment endpoint carries a path, because a relative one loses it' -ForEach @(
            @{ Environment = 'Proxy' }
            @{ Environment = 'ProxyNoSlash' }
        ) {
            # Measured against Microsoft.Graph.Authentication 2.41.2 by calling
            # InvokeMgGraphRequest.PrepareUri directly: a relative uri is rebuilt from the base
            # address's scheme and host only, so 'v1.0/users' against an endpoint of
            # https://proxy.contoso.com/graph/ is sent to /v1.0/users and the proxy path is gone.
            # Absolute is the only form that survives, and the endpoint it names is the one just
            # resolved from the live context, so nothing is pinned that the context did not say.
            $script:MtTestEnvironment = $Environment
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://proxy.contoso.com/graph/v1.0/users'
            }
        }

        It 'Keeps an explicit port, which a relative uri also drops' {
            $script:MtTestEnvironment = 'ProxyPort'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://proxy.contoso.com:8443/graph/v1.0/users'
            }
        }

        It 'Still sends a relative uri for a bare host on the default port, which every Microsoft cloud is' {
            # The property this change exists for: no published endpoint is written into the
            # request, so the SDK routes it to whatever environment is connected.
            foreach ($env in @('Global', 'China', 'USGov')) {
                $script:MtTestEnvironment = $env
                InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users' -DisablePaging }
            }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'v1.0/users' } -Times 3 -Exactly
        }

        It 'Posts a batch to the absolute versioned root when the environment endpoint has a path' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(@{ id = 0; body = @{ value = @() } }, @{ id = 1; body = @{ value = @() } }) }
            }
            $script:MtTestEnvironment = 'Proxy'
            InModuleScope Maester { $null = Invoke-MtGraphRequest -RelativeUri 'users', 'groups' -DisablePaging }

            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Uri -eq 'https://proxy.contoso.com/graph/v1.0/$batch'
            }
            # The subrequest urls stay relative to the versioned root, which is what the batch
            # endpoint expects, and carry neither the host nor the proxy path.
            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            $requests.url | Should -Be @('users', 'groups')
        }

        It 'Keeps unique ids and query parameters in the subrequest url' {
            $script:MtBatchBody = $null
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $script:MtBatchBody = $Body
                @{ responses = @(@{ id = 0; body = @{ value = @() } }, @{ id = 1; body = @{ value = @() } }) }
            }
            InModuleScope Maester {
                $null = Invoke-MtGraphRequest -RelativeUri 'users' -UniqueId 'a@contoso.com', 'b@contoso.com' -Select 'displayName' -GraphBaseUri 'https://proxy.contoso.com/graph/' -DisablePaging
            }
            $requests = ($script:MtBatchBody | ConvertFrom-Json).requests
            $requests.url | Should -Be @('users/a@contoso.com?$select=displayName', 'users/b@contoso.com?$select=displayName')
        }
    }
}
