BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

# Invoke-MtGraphRequest -OutputType Json: each object as the JSON text Graph sent, through the same paging, batching,
# cache and fixture replay as every other output type.
Describe 'Invoke-MtGraphRequest -OutputType Json' {
    BeforeEach {
        InModuleScope Maester {
            $__MtSession.GraphCache = @{}
            $__MtSession.GraphBaseUri = $null
            Clear-MtGraphCache
        }
        Mock Get-MgContext -ModuleName Maester { @{ Environment = 'Global'; TenantId = 'contoso-tenant' } }
        Mock Get-MgEnvironment -ModuleName Maester { @{ GraphEndpoint = 'https://graph.microsoft.com/' } }
    }

    Context 'Single requests and paging' {
        It 'Returns the text of each item exactly as Graph wrote it, asking the SDK for Json' {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                '{"@odata.context":"https://graph.microsoft.com/v1.0/$metadata#users","value":[{"id":"1","createdDateTime":"2026-01-01T00:00:00.1200000Z","n":1.50},{"id":"2","displayName":"2026-01-01"}]}'
            }
            $result = @(Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Json)

            $result | Should -HaveCount 2
            $result[0] | Should -BeExactly '{"id":"1","createdDateTime":"2026-01-01T00:00:00.1200000Z","n":1.50}'
            $result[1] | Should -BeExactly '{"id":"2","displayName":"2026-01-01"}'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $OutputType -eq 'Json' }
        }

        It 'Returns a single object whole, even one with a value property of its own' {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                '{"@odata.context":"https://graph.microsoft.com/beta/$metadata#settings/$entity","id":"s","value":[{"name":"a"}]}'
            }
            $result = @(Invoke-MtGraphRequest -RelativeUri 'settings' -ApiVersion beta -OutputType Json)

            $result | Should -HaveCount 1
            $result[0] | Should -BeExactly '{"@odata.context":"https://graph.microsoft.com/beta/$metadata#settings/$entity","id":"s","value":[{"name":"a"}]}'
        }

        It 'Returns an object whose value array sits beside other properties whole, even without $entity' {
            Mock Invoke-MgGraphRequest -ModuleName Maester { '{"id":"s","value":[1,2]}' }
            Invoke-MtGraphRequest -RelativeUri 'settings' -OutputType Json | Should -BeExactly '{"id":"s","value":[1,2]}'
        }

        It 'Follows every nextLink and caches the consolidated result under the original request only' {
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'v1.0/users' } {
                '{"value":[{"id":"page1"}],"@odata.nextLink":"https://graph.microsoft.com/v1.0/users?$skiptoken=t1"}'
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/users?$skiptoken=t1' } {
                '{"value":[{"id":"page2","when":"2026-01-01T00:00:00.1200000Z"}]}'
            }
            $result = @(Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Json)

            $result | Should -Be @('{"id":"page1"}', '{"id":"page2","when":"2026-01-01T00:00:00.1200000Z"}')
            InModuleScope Maester {
                @($__MtSession.GraphCache.Keys) | Should -Be @('https://graph.microsoft.com/v1.0/users_[Json]_{contoso-tenant}')
            }
        }

        It 'Returns only the items of the first page with -DisablePaging' {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                '{"value":[{"id":"page1"}],"@odata.nextLink":"https://graph.microsoft.com/v1.0/users?$skiptoken=t1"}'
            }
            Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Json -DisablePaging | Should -BeExactly '{"id":"page1"}'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
        }

        It 'Answers the second request from the cache, apart from the PSObject response for the same uri' {
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $OutputType -eq 'Json' } { '{"value":[{"id":"json"}]}' }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $OutputType -eq 'PSObject' } { [pscustomobject]@{ value = @([pscustomobject]@{ id = 'object' }) } }

            $first = Invoke-MtGraphRequest -RelativeUri 'groups' -OutputType Json
            $second = Invoke-MtGraphRequest -RelativeUri 'groups' -OutputType Json
            $object = Invoke-MtGraphRequest -RelativeUri 'groups'

            $first | Should -BeExactly '{"id":"json"}'
            $second | Should -BeExactly '{"id":"json"}'
            $object.id | Should -Be 'object'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $OutputType -eq 'Json' }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $OutputType -eq 'PSObject' }
        }

        It 'Leaves the default output unchanged: objects, read from the SDK as PSObject' {
            Mock Invoke-MgGraphRequest -ModuleName Maester { [pscustomobject]@{ '@odata.context' = 'ctx'; value = @([pscustomobject]@{ id = '1' }) } }
            $result = Invoke-MtGraphRequest -RelativeUri 'groups'
            $result.id | Should -Be '1'
            $result | Should -BeOfType ([pscustomobject])
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $OutputType -eq 'PSObject' }
        }

        It 'Remembers a 404 and throws it again without asking Graph' {
            Mock Invoke-MgGraphRequest -ModuleName Maester {
                $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)
                $exception = [Microsoft.Graph.PowerShell.Authentication.Helpers.HttpResponseException]::new('Response status code does not indicate success: NotFound (Not Found).', $response)
                throw [System.Management.Automation.ErrorRecord]::new($exception, 'InvokeGraphHttpResponseException', [System.Management.Automation.ErrorCategory]::InvalidOperation, $null)
            }
            { Invoke-MtGraphRequest -RelativeUri 'groups/gone' -OutputType Json } | Should -Throw '*Not Found*'
            { Invoke-MtGraphRequest -RelativeUri 'groups/gone' -OutputType Json } | Should -Throw '*Not Found*'
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly
        }
    }

    Context 'Batching' {
        BeforeEach {
            # Answers each request with an object named after the last segment of its url; 'gone' is a 404 and
            # 'paged' has a next page.
            $script:MtBatchBodies = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                $script:MtBatchBodies.Add($Body)
                $responses = foreach ($request in ($Body | ConvertFrom-Json).requests) {
                    $name = ($request.url -split '/')[-1]
                    switch ($name) {
                        'gone' { '{{"id":"{0}","status":404,"headers":{{}},"body":{{"error":{{"code":"Request_ResourceNotFound","message":"Resource does not exist."}}}}}}' -f $request.id }
                        'paged' { '{{"id":"{0}","status":200,"headers":{{}},"body":{{"value":[{{"id":"paged-1"}}],"@odata.nextLink":"https://graph.microsoft.com/v1.0/groups/paged?$skiptoken=t1"}}}}' -f $request.id }
                        default { '{{"id":"{0}","status":200,"headers":{{}},"body":{{"id":"{1}","when":"2026-01-01T00:00:00.1200000Z"}}}}' -f $request.id, $name }
                    }
                }
                '{"responses":[' + (@($responses) -join ',') + ']}'
            }
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'GET' } {
                if ("$Uri" -like '*skiptoken=t1') { return '{"value":[{"id":"paged-2"}]}' }
                '{{"id":"{0}","source":"single"}}' -f ("$Uri" -split '/')[-1]
            }
        }

        AfterEach {
            Remove-Variable -Name MtBatchBodies -Scope Script -ErrorAction SilentlyContinue
        }

        It 'Returns the body of each request as Graph wrote it, in the order asked, and skips a 404' {
            $result = @(Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone', 'b' -OutputType Json)

            $result | Should -Be @('{"id":"a","when":"2026-01-01T00:00:00.1200000Z"}', '{"id":"b","when":"2026-01-01T00:00:00.1200000Z"}')
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $OutputType -eq 'Json' }
        }

        It 'Follows the nextLink of a paged response in a batch and caches it under its own request' {
            $result = @(Invoke-MtGraphRequest -RelativeUri 'groups/paged', 'groups/a' -OutputType Json)

            $result | Should -Be @('{"id":"paged-1"}', '{"id":"paged-2"}', '{"id":"a","when":"2026-01-01T00:00:00.1200000Z"}')
            InModuleScope Maester {
                @($__MtSession.GraphCache['https://graph.microsoft.com/v1.0/groups/paged_[Json]_{contoso-tenant}'].value) | Should -Be @('{"id":"paged-1"}', '{"id":"paged-2"}')
            }
        }

        It 'Answers a single request from the cache a batch filled, and remembers the 404' {
            $null = Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' -OutputType Json

            Invoke-MtGraphRequest -RelativeUri 'groups/a' -OutputType Json | Should -BeExactly '{"id":"a","when":"2026-01-01T00:00:00.1200000Z"}'
            { Invoke-MtGraphRequest -RelativeUri 'groups/gone' -OutputType Json } | Should -Throw '*Not Found*'
            $again = @(Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'gone' -OutputType Json)
            $again | Should -Be @('{"id":"a","when":"2026-01-01T00:00:00.1200000Z"}')
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 0 -Exactly -ParameterFilter { $Method -eq 'GET' }
            Should -Invoke Invoke-MgGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
        }

        It 'Throws when a request in a batch fails' {
            Mock Invoke-MgGraphRequest -ModuleName Maester -ParameterFilter { $Method -eq 'POST' } {
                '{"responses":[{"id":"0","status":200,"body":{"id":"a"}},{"id":"1","status":403,"body":{"error":{"code":"Authorization_RequestDenied","message":"Insufficient privileges."}}}]}'
            }
            { Invoke-MtGraphRequest -RelativeUri 'groups' -UniqueId 'a', 'b' -OutputType Json } | Should -Throw '*status 403 (Authorization_RequestDenied)*'
        }
    }
}

Describe 'Invoke-MtGraphRequest -OutputType Json in Graph replay' {
    BeforeAll {
        $script:FixtureRoot = (Resolve-Path "$PSScriptRoot/../fixtures/graph-replay").Path
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-basic'
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    It 'Answers a single request from its fixture, with the date as the fixture wrote it' {
        $location = @(Invoke-MtGraphRequest -RelativeUri 'identity/conditionalAccess/namedLocations' -OutputType Json)
        $location | Should -HaveCount 1
        $location[0] | Should -BeLike '*"modifiedDateTime":"2026-06-01T12:00:00.1200000Z"*'
        $location[0] | Should -Not -BeLike '*@odata.context*'
    }

    It 'Answers a singleton whole' {
        $policy = @(Invoke-MtGraphRequest -RelativeUri 'policies/authorizationPolicy' -ApiVersion beta -OutputType Json)
        $policy | Should -HaveCount 1
        ($policy[0] | ConvertFrom-Json).id | Should -Be 'authorizationPolicy'
    }

    It 'Answers a batch request by request from the fixtures' {
        $uris = 'deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d001/assignments', 'deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d002/assignments'
        $assignments = @(Invoke-MtGraphRequest -RelativeUri $uris -ApiVersion beta -OutputType Json)
        $assignments | Should -HaveCount 1
        ($assignments[0] | ConvertFrom-Json).target.groupId | Should -Be 'fa4efa4e-0000-4000-8000-00000000a002'
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
    }
}

Describe 'ConvertFrom-MtGraphJsonResponse' {
    It 'Keeps the annotations of a collection as values and its items as text' {
        InModuleScope Maester {
            $page = ConvertFrom-MtGraphJsonResponse -Json '{"@odata.context":"ctx","@odata.count":2,"@odata.nextLink":"https://next","value":[{"a":"2026-01-01"},"plain"]}'
            $page.'@odata.count' | Should -Be 2
            $page.'@odata.nextLink' | Should -BeExactly 'https://next'
            $page.value | Should -Be @('{"a":"2026-01-01"}', '"plain"')
        }
    }

    It 'Returns an empty collection with no items' {
        InModuleScope Maester {
            $page = ConvertFrom-MtGraphJsonResponse -Json '{"value":[]}'
            @($page.value).Count | Should -Be 0
        }
    }

    It 'Returns $null for an empty body' {
        InModuleScope Maester { ConvertFrom-MtGraphJsonResponse -Json '' | Should -BeNullOrEmpty }
    }

    It 'Reads a batch response: ids as text, the error of a failed request as an object, a body as text' {
        InModuleScope Maester {
            $batch = ConvertFrom-MtGraphJsonResponse -Batch -Json '{"responses":[{"id":1,"status":429,"headers":{"Retry-After":"3"}},{"id":"2","status":404,"body":{"error":{"code":"NotFound"}}},{"id":"3","status":200,"body":{"id":"x"}}]}'
            $batch.responses | Should -HaveCount 3
            $batch.responses[0].id | Should -BeExactly '1'
            $batch.responses[0].headers.'Retry-After' | Should -Be '3'
            $batch.responses[1].body.error.code | Should -Be 'NotFound'
            $batch.responses[2].body | Should -BeExactly '{"id":"x"}'
        }
    }
}
