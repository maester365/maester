Describe 'App registration implicit grant check' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtAppImplicitGrantAccessToken

        function Get-TestApp {
            param(
                [string] $Name,
                [switch] $AccessTokens,
                [switch] $IdTokens,
                [string[]] $WebRedirectUri = @(),
                [string[]] $SpaRedirectUri = @(),
                [switch] $NoWeb
            )

            $Web = $null
            if (-not $NoWeb) {
                $Web = [pscustomobject]@{
                    redirectUris          = $WebRedirectUri
                    implicitGrantSettings = [pscustomobject]@{
                        enableAccessTokenIssuance = [bool] $AccessTokens
                        enableIdTokenIssuance     = [bool] $IdTokens
                    }
                }
            }

            return [pscustomobject]@{
                id          = "id-$Name"
                appId       = "appid-$Name"
                displayName = $Name
                web         = $Web
                spa         = [pscustomobject]@{ redirectUris = $SpaRedirectUri }
            }
        }
    }

    BeforeEach {
        $script:TestResult = $null

        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)

            $script:TestResult = $Result
        }
    }

    It 'passes when the tenant has no app registration' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtAppImplicitGrantAccessToken | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
    }

    It 'passes when no app registration allows access tokens through the implicit grant' {
        $Apps = @(
            Get-TestApp -Name 'spa-pkce' -SpaRedirectUri 'https://app.contoso.com'
            Get-TestApp -Name 'web-hybrid' -IdTokens -WebRedirectUri 'https://app.contoso.com/signin-oidc'
            Get-TestApp -Name 'no-web' -NoWeb
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
        $script:TestResult | Should -Not -Match 'web-hybrid'
    }

    It 'fails and lists each app registration that allows access tokens' {
        $Apps = @(
            Get-TestApp -Name 'legacy-spa' -AccessTokens -IdTokens -SpaRedirectUri 'https://spa.contoso.com'
            Get-TestApp -Name 'token-only' -AccessTokens -WebRedirectUri 'https://api.contoso.com/callback'
            Get-TestApp -Name 'clean' -SpaRedirectUri 'https://clean.contoso.com'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeFalse
        $script:TestResult | Should -Match 'Found 2 app registration'
        $script:TestResult | Should -Match '\[legacy-spa\]\([^)]*/~/Authentication/appId/appid-legacy-spa/'
        $script:TestResult | Should -Match '\[legacy-spa\][^\n]*\| Yes \|'
        $script:TestResult | Should -Match '\[token-only\][^\n]*\| No \|'
        $script:TestResult | Should -Not -Match '\[clean\]'
    }

    It 'marks jwt.ms as a token viewer in the redirect URIs' {
        $Apps = @(Get-TestApp -Name 'user-flow-test' -AccessTokens -IdTokens -SpaRedirectUri 'https://jwt.ms')
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeFalse
        $script:TestResult | Should -Match '\[user-flow-test\][^\n]*\(token viewer\)'
    }

    It 'marks jwt.io as a token viewer in the redirect URIs' {
        $Apps = @(Get-TestApp -Name 'jwt-io-test' -AccessTokens -IdTokens -WebRedirectUri 'https://jwt.io')
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeFalse
        $script:TestResult | Should -Match '\[jwt-io-test\][^\n]*\(token viewer\)'
        # An app registration that fails is listed with the failing ones only, not again as a leftover.
        $script:TestResult | Should -Not -Match 'allow only ID tokens'
    }

    It 'lists app registrations that allow ID tokens to a token viewer without failing the check' {
        $Apps = @(
            Get-TestApp -Name 'jwt-test' -IdTokens -WebRedirectUri 'https://jwt.ms'
            Get-TestApp -Name 'jwt-io-test' -IdTokens -SpaRedirectUri 'https://jwt.io/'
            Get-TestApp -Name 'web-hybrid' -IdTokens -WebRedirectUri 'https://app.contoso.com/signin-oidc'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeTrue
        $script:TestResult | Should -Match '2 app registration\(s\) allow only ID tokens'
        $script:TestResult | Should -Match '\[jwt-test\]'
        $script:TestResult | Should -Match '\[jwt-io-test\]'
        $script:TestResult | Should -Not -Match '\[web-hybrid\]'
    }

    It 'does not treat a look-alike host or path as a token viewer' {
        $LookAlikes = 'https://jwt.ms.contoso.com', 'https://contoso.com/jwt.ms', 'https://jwt.io.contoso.com', 'https://contoso.com/jwt.io'
        $Apps = @(Get-TestApp -Name 'look-alike' -IdTokens -WebRedirectUri $LookAlikes)
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeTrue
        $script:TestResult | Should -Not -Match '\[look-alike\]'
    }

    It 'escapes Markdown in app names' {
        $Apps = @(Get-TestApp -Name 'pipe|name' -AccessTokens -WebRedirectUri 'https://contoso.com/callback')
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Apps }

        Test-MtAppImplicitGrantAccessToken | Should -BeFalse
        $script:TestResult | Should -Match 'pipe\\\|name'
    }

    It 'reads every app registration with its web and single-page app settings' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtAppImplicitGrantAccessToken | Out-Null
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter {
            $RelativeUri -eq 'applications' -and $Select -contains 'web' -and $Select -contains 'spa'
        }
    }
}
