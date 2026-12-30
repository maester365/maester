BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    $script:createdStubs = @()
    if (-not (Get-Command 'Invoke-AzRest' -ErrorAction SilentlyContinue)) {
        function global:Invoke-AzRest {
            [CmdletBinding()]
            param([string] $Method, [string] $Path, [object] $Uri, [string] $Payload)
            $null = $PSBoundParameters
        }
        $script:createdStubs += 'Invoke-AzRest'
    }
    if (-not (Get-Command 'Get-AzContext' -ErrorAction SilentlyContinue)) {
        New-Item -Path 'function:global:Get-AzContext' -Value { } | Out-Null
        $script:createdStubs += 'Get-AzContext'
    }
}

AfterAll {
    foreach ($cmd in $script:createdStubs) {
        Remove-Item -Path "function:global:$cmd" -ErrorAction SilentlyContinue
    }
}

Describe 'MT.1056 root role assignments' -Tag 'Unit' {
    BeforeAll {
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtUserAccessAdmin
    }

    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
        Mock -ModuleName Maester Get-MtDirectoryObjects { 'Matching principal' }
    }

    It 'passes when root scope has only a Reader assignment' {
        Mock -ModuleName Maester Invoke-MtAzureRequest {
            [pscustomobject]@{
                value = @([pscustomobject]@{ properties = [pscustomobject]@{
                            principalId = 'reader'
                            roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7'
                        } })
            }
        }

        Test-MtUserAccessAdmin | Should -BeTrue
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 0 -Exactly
    }

    It 'does not pass when assignment results are incomplete' {
        Mock -ModuleName Maester Invoke-MtAzureRequest {
            [pscustomobject]@{
                value = @([pscustomobject]@{ properties = [pscustomobject]@{
                            principalId = 'reader'
                            roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7'
                        } })
                nextLink = 'https://management.azure.com/page2'
            }
        }

        Test-MtUserAccessAdmin | Should -Be $null
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 0 -Exactly
    }

    It 'passes and records a result when the assignment list is empty' {
        Mock -ModuleName Maester Invoke-MtAzureRequest { [pscustomobject]@{ value = @() } }

        Test-MtUserAccessAdmin | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like 'Well done.*' }
    }

    It 'does not pass when the response <Label>' -ForEach @(
        @{ Label = 'has a null assignment list'; Response = [pscustomobject]@{ value = $null } }
        @{ Label = 'has no value property'; Response = [pscustomobject]@{} }
    ) {
        Mock -ModuleName Maester Invoke-MtAzureRequest { $Response }

        { Test-MtUserAccessAdmin } | Should -Throw '*no list of role assignments*'
    }

    It 'reports only User Access Administrator principals from mixed assignments' {
        Mock -ModuleName Maester Invoke-MtAzureRequest {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ properties = [pscustomobject]@{
                            principalId = 'reader'
                            roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7'
                        } }
                    [pscustomobject]@{ properties = [pscustomobject]@{
                            principalId = 'admin'
                            roleDefinitionId = '/providers/Microsoft.Authorization/roleDefinitions/18D7D88D-D35E-4FB5-A5C3-7773C20A72D9'
                        } }
                )
            }
        }

        Test-MtUserAccessAdmin | Should -BeFalse
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 1 -Exactly
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            @($ObjectId).Count -eq 1 -and $ObjectId[0] -eq 'admin'
        }
    }

    It 'does not pass when an assignment lacks its role definition ID' {
        Mock -ModuleName Maester Invoke-MtAzureRequest {
            [pscustomobject]@{ value = @([pscustomobject]@{ properties = [pscustomobject]@{ principalId = 'unknown' } }) }
        }

        { Test-MtUserAccessAdmin } | Should -Throw '*no role definition ID*'
    }
}

Describe 'Invoke-MtAzureRequest' -Tag 'Unit' {
    BeforeEach {
        Clear-MtGraphCache
    }

    Context 'Azure Resource Manager requests' {
        It 'returns the parsed body for a successful response' {
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}]}' } }

            $result = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments'

            $result.value.id | Should -Be 'a'
        }

        It 'returns $null when Azure answers <Status>, so callers can skip as not authorized' -ForEach @(
            @{ Status = 401 }
            @{ Status = 403 }
        ) {
            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = $Status; Content = '{"error":{"code":"AuthorizationFailed"}}' }
            }.GetNewClosure()

            Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' | Should -BeNullOrEmpty
        }

        It 'throws on non-2xx ARM GET responses other than 401 and 403' {
            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 500; Content = '{"error":{"code":"InternalServerError","message":"Backend failed"}}' }
            }

            { Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' } | Should -Throw '*HTTP 500*InternalServerError*'
        }
    }

    Context 'Session caching' {
        It 'caches ARM GET responses by normalized path and API version' {
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"cached"}]}' } }

            $first = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -ApiVersion '2022-04-01'
            $second = Invoke-MtAzureRequest -RelativeUri '/providers/Microsoft.Authorization/roleAssignments' -ApiVersion '2022-04-01'

            $first.value[0].id | Should -Be 'cached'
            $second.value[0].id | Should -Be 'cached'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 1 -Exactly
        }

        It 'uses distinct cache entries for different API versions and filters' {
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"ok"}]}' } }

            $null = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -ApiVersion '2022-04-01'
            $null = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -ApiVersion '2024-11-01'
            $null = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -ApiVersion '2022-04-01' -Filter 'atScope()'

            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 3 -Exactly
        }

        It 're-queries Azure with -DisableCache without overwriting the cached snapshot, and refreshes after Clear-MtGraphCache' {
            $script:callCount = 0
            Mock -ModuleName Maester Invoke-AzRest {
                $script:callCount++
                [pscustomobject]@{ StatusCode = 200; Content = "{`"value`":[{`"id`":`"$($script:callCount)`"}]}" }
            }

            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].id | Should -Be '1'
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].id | Should -Be '1'
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions' -DisableCache).value[0].id | Should -Be '2'
            # The bypassed call must not replace the session snapshot cached earlier.
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].id | Should -Be '1'
            Clear-MtGraphCache
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].id | Should -Be '3'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 3 -Exactly
        }

        It 'isolates cached ARM and -Graph responses across Azure tenant, account and endpoint contexts' {
            $script:tenantId = 'tenant-a'
            $script:accountId = 'user-a@contoso.com'
            $script:armUrl = 'https://management.azure.com/'
            Mock -ModuleName Maester Get-AzContext {
                [pscustomobject]@{
                    Tenant      = [pscustomobject]@{ Id = $script:tenantId }
                    Account     = [pscustomobject]@{ Id = $script:accountId }
                    Environment = [pscustomobject]@{
                        ResourceManagerUrl = $script:armUrl
                        ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' }
                    }
                }
            }
            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 200; Content = "{`"value`":[{`"tenant`":`"$($script:tenantId)`",`"account`":`"$($script:accountId)`"}]}" }
            }

            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].tenant | Should -Be 'tenant-a'
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].tenant | Should -Be 'tenant-a'

            $script:tenantId = 'tenant-b'
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].tenant | Should -Be 'tenant-b'

            $script:accountId = 'user-b@contoso.com'
            (Invoke-MtAzureRequest -RelativeUri 'subscriptions').value[0].account | Should -Be 'user-b@contoso.com'

            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 3 -Exactly

            $script:tenantId = 'tenant-a'
            (Invoke-MtAzureRequest -RelativeUri 'applications' -Graph).value[0].tenant | Should -Be 'tenant-a'
            $script:tenantId = 'tenant-b'
            (Invoke-MtAzureRequest -RelativeUri 'applications' -Graph).value[0].tenant | Should -Be 'tenant-b'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 5 -Exactly
        }

        It 'invalidates cached GET entries after a successful write so read-after-write sees fresh data' {
            Mock -ModuleName Maester Get-AzContext {
                [pscustomobject]@{
                    Tenant      = [pscustomobject]@{ Id = 'tenant-a' }
                    Account     = [pscustomobject]@{ Id = 'admin@contoso.com' }
                    Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' } }
                }
            }
            $script:creds = @()
            Mock -ModuleName Maester Invoke-AzRest {
                if ($Method -eq 'POST') {
                    $script:creds += @{ name = 'cred-1' }
                    return [pscustomobject]@{ StatusCode = 201; Content = '{"name":"cred-1"}' }
                }
                $json = @{ value = $script:creds } | ConvertTo-Json -Depth 5
                [pscustomobject]@{ StatusCode = 200; Content = $json }
            }

            (Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Graph).value | Should -BeNullOrEmpty
            $null = Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Method POST -Payload '{"name":"cred-1"}' -Graph
            $afterWrite = Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Graph

            @($afterWrite.value).Count | Should -Be 1
            $afterWrite.value[0].name | Should -Be 'cred-1'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 3 -Exactly
        }

        It 'normalizes lowercase -Method get so writes invalidate the cached entry' {
            Mock -ModuleName Maester Get-AzContext {
                [pscustomobject]@{
                    Tenant      = [pscustomobject]@{ Id = 'tenant-a' }
                    Account     = [pscustomobject]@{ Id = 'admin@contoso.com' }
                    Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' } }
                }
            }
            $script:version = 1
            Mock -ModuleName Maester Invoke-AzRest {
                if ($Method -eq 'POST') {
                    $script:version++
                    return [pscustomobject]@{ StatusCode = 201; Content = '{"ok":true}' }
                }
                [pscustomobject]@{ StatusCode = 200; Content = "{`"value`":[{`"v`":$($script:version)}]}" }
            }

            (Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Method get -Graph).value[0].v | Should -Be 1
            $null = Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Method POST -Payload '{}' -Graph
            (Invoke-MtAzureRequest -RelativeUri 'applications/app-1/federatedIdentityCredentials' -Method get -Graph).value[0].v | Should -Be 2
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 3 -Exactly
        }

        It 'returns independent copies so caller mutations do not corrupt cached responses' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' } } } }
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"id":"app-1","tags":["original"]}' } }

            $first = Invoke-MtAzureRequest -RelativeUri 'applications/app-1' -Graph
            $first.tags[0] = 'mutated-by-caller'
            $second = Invoke-MtAzureRequest -RelativeUri 'applications/app-1' -Graph

            $second.tags[0] | Should -Be 'original'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 1 -Exactly
        }

        It 'does not cache 401/403 responses or non-GET requests' {
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed"}}' } }

            Invoke-MtAzureRequest -RelativeUri 'subscriptions' | Should -BeNullOrEmpty
            Invoke-MtAzureRequest -RelativeUri 'subscriptions' | Should -BeNullOrEmpty
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly

            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"ok":true}' } }
            $null = Invoke-MtAzureRequest -RelativeUri 'subscriptions' -Method POST -Payload '{}'
            $null = Invoke-MtAzureRequest -RelativeUri 'subscriptions' -Method POST -Payload '{}'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly -ParameterFilter { $Method -eq 'POST' }
        }

        It 'caches -Graph GET responses and clears them with Clear-MtGraphCache' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' } } } }
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"app1"}]}' } }

            $null = Invoke-MtAzureRequest -RelativeUri 'applications' -Graph
            $null = Invoke-MtAzureRequest -RelativeUri 'applications' -Graph
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 1 -Exactly

            Clear-MtGraphCache
            $null = Invoke-MtAzureRequest -RelativeUri 'applications' -Graph
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly
        }
    }

    Context 'ARM nextLink pagination' {
        It 'follows nextLink across pages, merges values and caches the combined response' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }
            Mock -ModuleName Maester Invoke-AzRest {
                if ($Uri -eq 'https://management.azure.com/page2') {
                    return [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' }
                }
                return [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/page2"}' }
            }

            $first = Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/providers/Microsoft.SecurityInsights/alertRules'
            $second = Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/providers/Microsoft.SecurityInsights/alertRules'

            $first.value.id | Should -Be @('a', 'b')
            $first.PSObject.Properties['nextLink'] | Should -BeNullOrEmpty
            $second.value.id | Should -Be @('a', 'b')
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly
        }

        It 'preserves page 1 rows and nextLink without caching when a subsequent page returns 403' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }
            Mock -ModuleName Maester Invoke-AzRest {
                if ($Uri -eq 'https://management.azure.com/page2') {
                    return [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed"}}' }
                }
                return [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/page2"}' }
            }

            $first = Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/tables'
            $first.value.id | Should -Be @('a')
            $first.nextLink | Should -Be 'https://management.azure.com/page2'

            $second = Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/tables'
            $second.value.id | Should -Be @('a')
            $second.nextLink | Should -Be 'https://management.azure.com/page2'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 4 -Exactly
        }

        It 'throws and does not cache when pagination repeats a nextLink' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }
            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/page2"}' }
            }

            { Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/loop' } | Should -Throw '*repeated nextLink*'
            { Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/loop' } | Should -Throw '*repeated nextLink*'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 4 -Exactly
        }

        It 'returns only the response of a write that clears cached entries' {
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[]}' } } -ParameterFilter { $Method -eq 'GET' }
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 201; Content = '{"id":"new-app"}' } } -ParameterFilter { $Method -eq 'POST' }

            $null = Invoke-MtAzureRequest -RelativeUri 'applications' -Graph
            $result = @(Invoke-MtAzureRequest -RelativeUri 'applications' -Method POST -Payload '{}' -Graph)

            $result.Count | Should -Be 1
            $result[0].id | Should -Be 'new-app'
        }

        It 'throws and does not cache when a later page is <Label>' -ForEach @(
            @{ Label = 'an empty object'; Body = '{}' }
            @{ Label = 'blank'; Body = '' }
        ) {
            $page = $Body
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/page2"}' } } -ParameterFilter { $Path }
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = $page } }.GetNewClosure() -ParameterFilter { $Uri }

            { Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' } | Should -Throw '*without a value list*'
            { Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' } | Should -Throw '*without a value list*'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 4 -Exactly
        }

        It 'rejects non-HTTPS or cross-host nextLink values' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }

            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 200; Content = '{"value":[],"nextLink":"http://management.azure.com/page2"}' }
            }
            { Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/bad-scheme' } | Should -Throw '*Invalid Azure Resource Manager nextLink*'

            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 200; Content = '{"value":[],"nextLink":"https://evil.example/page2"}' }
            }
            { Invoke-MtAzureRequest -RelativeUri 'subscriptions/sub1/bad-host' } | Should -Throw '*unexpected host*'
        }
    }

    Context 'Azure Resource Manager writes' {
        It 'does not hide a denied <Method> behind a $null result' -ForEach @(
            @{ Method = 'POST' }
            @{ Method = 'PATCH' }
            @{ Method = 'PUT' }
            @{ Method = 'DELETE' }
        ) {
            Mock -ModuleName Maester Invoke-AzRest {
                [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed"}}' }
            }

            $result = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -Method $Method

            $result.error.code | Should -Be 'AuthorizationFailed'
        }
    }

    Context 'Microsoft Graph requests through Azure' {
        It 'still returns the error body for a 403 so the app commands can read it' {
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.com' } } } }
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"Forbidden"}}' } }

            $result = Invoke-MtAzureRequest -RelativeUri 'applications' -Graph

            $result.error.code | Should -Be 'Forbidden'
        }

        # Azure reports the Graph address without a trailing slash (https://graph.microsoft.com).
        It 'builds the request address from "<Base>" and "<Relative>"' -ForEach @(
            @{ Base = 'https://graph.microsoft.com'; Relative = 'applications' }
            @{ Base = 'https://graph.microsoft.com/'; Relative = 'applications' }
            @{ Base = 'https://graph.microsoft.com'; Relative = '/applications' }
            @{ Base = 'https://graph.microsoft.us'; Relative = 'servicePrincipals/abc/appRoleAssignments' }
        ) {
            $graphUrl = $Base
            Mock -ModuleName Maester Get-AzContext { [pscustomobject]@{ Environment = [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = $graphUrl } } } }.GetNewClosure()
            Mock -ModuleName Maester Invoke-AzRest { [pscustomobject]@{ StatusCode = 200; Content = '{}' } }

            $null = Invoke-MtAzureRequest -RelativeUri $Relative -Graph

            $expected = '{0}/v1.0/{1}' -f $Base.TrimEnd('/'), $Relative.TrimStart('/')
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -eq $expected }
        }
    }
}
