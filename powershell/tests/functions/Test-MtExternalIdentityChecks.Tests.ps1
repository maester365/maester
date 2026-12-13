Describe 'External identity checks MT.1277-1283' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MT1277, Test-MT1278, Test-MT1279, Test-MT1280, Test-MT1281, Test-MT1282, Test-MT1283
    }

    BeforeEach {
        $script:result = $null
        $script:skip = $null
        $script:skipError = $null
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedError)
            $script:result = $Result
            $script:skip = $SkippedBecause
            $script:skipError = $SkippedError
        }
    }

    Context 'MT.1277 user flow links' {
        It 'is not applicable with no user flows' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @() } }
            Test-MT1277 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
            $script:result | Should -BeNullOrEmpty
        }

        It 'passes for a linked flow in the Graph response wrapper' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                @{ value = @(@{ id = 'flow-id'; conditions = @{ applications = @{ includeApplications = @('app-id') } } }) }
            }
            Test-MT1277 | Should -BeTrue
            $script:skip | Should -BeNullOrEmpty
        }

        It 'evaluates multiple flows in the Graph response wrapper' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                @{ value = @(
                    @{ id = 'linked-flow'; displayName = 'Linked flow'; conditions = @{ applications = @{ includeApplications = @('app-id') } } }
                    @{ id = 'unlinked-flow'; displayName = 'Unlinked flow'; conditions = @{ applications = @{ includeApplications = @() } } }
                ) }
            }
            Test-MT1277 | Should -BeFalse
            $script:result | Should -Match 'Unlinked user flows \(1 of 2\)'
            $script:result | Should -Match 'Unlinked flow'
        }

        It 'surfaces an error when the user-flow lookup fails' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is unavailable' }
            { Test-MT1277 } | Should -Throw '*Graph is unavailable*'
            $script:skip | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $ErrorAction -eq 'Stop' }
        }

        It 'fails for an unlinked flow and escapes its name' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                @{ value = @(@{ id = 'flow-id'; displayName = 'Flow | [Sign in](https://phish.example)'; conditions = @{ applications = @{ includeApplications = @() } } }) }
            }
            Test-MT1277 | Should -BeFalse
            $script:result | Should -Match ([regex]::Escape('Flow \| \[Sign in\]\(https\://phish.example\)'))
        }
    }

    Context 'MT.1278 user flow existence' {
        It 'fails with no user flows' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @() } }
            Test-MT1278 | Should -BeFalse
            $script:result | Should -Be 'User flows configured: 0'
        }

        It 'passes with a user flow' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @(@{ id = 'flow-id' }) } }
            Test-MT1278 | Should -BeTrue
            $script:result | Should -Be 'User flows configured: 1'
        }

        It 'skips when the flow read is forbidden' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' }
            Test-MT1278 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotAuthorized'
            $script:result | Should -BeNullOrEmpty
        }

        It 'reports other flow read errors' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is unavailable' }
            Test-MT1278 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'Error'
            $script:skipError.Exception.Message | Should -Be 'Graph is unavailable'
        }
    }

    Context 'MT.1279 identity provider links' {
        It 'is not applicable when no custom providers exist' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @(@{ identityProviderType = 'Google' }) } }
            Test-MT1279 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
            $script:result | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $RelativeUri -eq 'identity/identityProviders' }
        }

        It 'surfaces an error when the provider lookup fails' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is unavailable' }
            { Test-MT1279 } | Should -Throw '*Graph is unavailable*'
            $script:skip | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $ErrorAction -eq 'Stop' }
        }

        It 'passes for a linked custom provider' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'identity/identityProviders') {
                    return @{ value = @(@{ id = 'provider-id'; identityProviderType = 'OpenIDConnect' }) }
                }
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') {
                    return @{ value = @(@{ onAuthenticationMethodLoadStart = @{ identityProviders = @(@{ id = 'provider-id' }) } }) }
                }
                throw "Unexpected Graph request: $RelativeUri"
            }
            Test-MT1279 | Should -BeTrue
            $script:skip | Should -BeNullOrEmpty
        }

        It 'fails for an unlinked provider and escapes its name' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'identity/identityProviders') {
                    return @{ value = @(@{ id = 'provider-id'; displayName = 'Provider | [Sign in](https://phish.example)'; identityProviderType = 'OpenIDConnect' }) }
                }
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') { return @{ value = @() } }
                throw "Unexpected Graph request: $RelativeUri"
            }
            Test-MT1279 | Should -BeFalse
            $script:result | Should -Match ([regex]::Escape('Provider \| \[Sign in\]\(https\://phish.example\)'))
        }
    }

    Context 'MT.1280 linked application consent' {
        BeforeEach {
            $script:graphMissing = $false
            $script:failure = $null
            $script:grant = $true

            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*00000003-0000-0000-c000-000000000000*') {
                    if ($script:graphMissing) { return @{ value = @() } }
                    return @{ value = @(@{ id = 'graph-id' }) }
                }
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') {
                    return @{ value = @(@{ displayName = 'Flow'; conditions = @{ applications = @{ includeApplications = @('app-id') } } }) }
                }
                if ($RelativeUri -like 'servicePrincipals[?]*') {
                    if ($script:failure -eq 'servicePrincipal') { throw '403 Forbidden' }
                    return @{ value = @(@{ id = 'sp-id'; displayName = 'App' }) }
                }
                if ($RelativeUri -eq 'servicePrincipals/sp-id/oauth2PermissionGrants') {
                    if ($script:failure -eq 'grant403') { throw '403 Forbidden' }
                    if ($script:failure -eq 'grantError') { throw 'Graph is unavailable' }
                    if ($script:grant) {
                        return @{ value = @(@{ resourceId = 'graph-id'; scope = 'User.Read'; consentType = 'AllPrincipals' }) }
                    }
                    return @{ value = @() }
                }
                throw "Unexpected Graph request: $RelativeUri"
            }
        }

        It 'passes when admin consent is present' {
            Test-MT1280 | Should -BeTrue
            $script:skip | Should -BeNullOrEmpty
        }

        It 'is not applicable when there are no user flows' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @() } } -ParameterFilter { $RelativeUri -eq 'identity/authenticationEventsFlows' }
            Test-MT1280 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
            $script:result | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 0 -ParameterFilter { $RelativeUri -like 'servicePrincipals*' }
        }

        It 'is not applicable when flows have no linked applications' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                @{ value = @(@{ conditions = @{ applications = @{ includeApplications = @() } } }) }
            } -ParameterFilter { $RelativeUri -eq 'identity/authenticationEventsFlows' }
            Test-MT1280 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 0 -ParameterFilter { $RelativeUri -like 'servicePrincipals*' }
        }

        It 'fails when a successful grant lookup finds no grant' {
            $script:grant = $false
            Test-MT1280 | Should -BeFalse
            $script:result | Should -Match 'missing User.Read'
            $script:skip | Should -BeNullOrEmpty
        }

        It 'skips instead of reporting a missing grant when <failure> is forbidden' -ForEach @(
            @{ failure = 'servicePrincipal' }
            @{ failure = 'grant403' }
        ) {
            $script:failure = $failure
            Test-MT1280 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotAuthorized'
            $script:result | Should -BeNullOrEmpty
        }

        It 'reports other grant lookup errors instead of a finding' {
            $script:failure = 'grantError'
            Test-MT1280 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'Error'
            $script:skipError.Exception.Message | Should -Be 'Graph is unavailable'
            $script:result | Should -BeNullOrEmpty
        }

        It 'reports an error when the Graph service principal cannot be found' {
            $script:graphMissing = $true
            Test-MT1280 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'Error'
            $script:skipError.Exception.Message | Should -Match 'Microsoft Graph service principal was not found'
            $script:result | Should -BeNullOrEmpty
        }
    }

    Context 'MT.1281 application credentials' {
        It 'is not applicable with no user flows' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @() } }
            Test-MT1281 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
            $script:result | Should -BeNullOrEmpty
        }

        It 'is not applicable when flows have no linked applications' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                @{ value = @(@{ conditions = @{ applications = @{ includeApplications = @() } } }) }
            }
            Test-MT1281 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotApplicable'
        }

        It 'surfaces an error when the user-flow lookup fails' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is unavailable' }
            { Test-MT1281 } | Should -Throw '*Graph is unavailable*'
            $script:skip | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $ErrorAction -eq 'Stop' }
        }

        It 'passes for an application with a valid credential' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') {
                    return @{ value = @(@{ conditions = @{ applications = @{ includeApplications = @('app-id') } } }) }
                }
                if ($RelativeUri -like 'applications[?]*') {
                    return @{ value = @(@{ displayName = 'App'; keyCredentials = @(); passwordCredentials = @(@{ endDateTime = (Get-Date).AddDays(60) }) }) }
                }
                throw "Unexpected Graph request: $RelativeUri"
            }
            Test-MT1281 | Should -BeTrue
            $script:skip | Should -BeNullOrEmpty
        }

        It 'fails for an expired credential and escapes the flow, application and credential names' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') {
                    return @{ value = @(@{ displayName = 'Flow | one'; conditions = @{ applications = @{ includeApplications = @('app-id') } } }) }
                }
                if ($RelativeUri -like 'applications[?]*') {
                    return @{ value = @(@{ displayName = 'App | one'; keyCredentials = @(); passwordCredentials = @(@{ displayName = '[Sign in](https://phish.example)'; endDateTime = (Get-Date).AddDays(-1) }) }) }
                }
                throw "Unexpected Graph request: $RelativeUri"
            }
            Test-MT1281 | Should -BeFalse
            $script:result | Should -Match ([regex]::Escape('Flow \| one | App \| one'))
            $script:result | Should -Match ([regex]::Escape('\[Sign in\]\(https\://phish.example\)'))
            $script:result | Should -Match 'Expired'
        }

        It 'does not report missing credentials when the application read fails: <message>' -ForEach @(
            @{ message = '403 Forbidden'; expectedSkip = 'NotAuthorized' }
            @{ message = 'Graph is unavailable'; expectedSkip = 'Error' }
        ) {
            $script:applicationError = $message
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'identity/authenticationEventsFlows') {
                    return @{ value = @(@{ displayName = 'Flow'; conditions = @{ applications = @{ includeApplications = @('app-id') } } }) }
                }
                if ($RelativeUri -like 'applications[?]*') { throw $script:applicationError }
                throw "Unexpected Graph request: $RelativeUri"
            }
            Test-MT1281 | Should -BeNullOrEmpty
            $script:skip | Should -Be $expectedSkip
            $script:result | Should -BeNullOrEmpty
            if ($expectedSkip -eq 'Error') { $script:skipError.Exception.Message | Should -Be $message }
        }
    }

    Context 'MT.1282 pending guest invitations' {
        It 'passes when no guests are returned' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @() }
            Test-MT1282 | Should -BeTrue
            $script:result | Should -Match 'No guest users'
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $Filter -eq "userType eq 'Guest'" }
        }

        It 'fails for a stale invitation and escapes tenant text' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject]@{ displayName = 'Guest | [Sign in](https://phish.example)'; mail = 'a@example.com'; createdDateTime = (Get-Date).AddDays(-31); externalUserState = 'PendingAcceptance' }
            }
            Test-MT1282 | Should -BeFalse
            $script:result | Should -Match ([regex]::Escape('Guest \| \[Sign in\]\(https\://phish.example\)'))
            $script:result | Should -Match ([regex]::Escape('a\@example.com'))
        }
    }

    Context 'MT.1283 unknown display names' {
        It 'passes when no matching users are returned and filters at Graph' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { @() }
            Test-MT1283 | Should -BeTrue
            $script:result | Should -Match 'No users with an unknown display name'
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter { $RelativeUri -eq 'users' -and $Filter -eq "displayName eq 'Unknown'" }
        }

        It 'fails when a matching user is returned and escapes tenant text' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject]@{ id = 'user-id'; mail = 'a@example.com'; userType = 'Guest | [Sign in](https://phish.example)' }
            }
            Test-MT1283 | Should -BeFalse
            $script:result | Should -Match ([regex]::Escape('Guest \| \[Sign in\]\(https\://phish.example\)'))
            $script:result | Should -Match ([regex]::Escape('a\@example.com'))
        }

        It 'skips when the user read is forbidden' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' }
            Test-MT1283 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'NotAuthorized'
            $script:result | Should -BeNullOrEmpty
        }

        It 'reports other user read errors' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is unavailable' }
            Test-MT1283 | Should -BeNullOrEmpty
            $script:skip | Should -Be 'Error'
            $script:skipError.Exception.Message | Should -Be 'Graph is unavailable'
        }
    }
}
