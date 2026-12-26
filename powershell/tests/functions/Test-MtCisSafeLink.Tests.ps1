Describe 'Test-MtCisSafeLink (CIS M365 v8.0.0 2.1.1)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisSafeLink

        function New-SafeLinksPolicy {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
            param([string] $Name, [hashtable] $Override = @{})
            $policy = [ordered]@{
                Name                     = $Name
                Identity                 = $Name
                EnableSafeLinksForEmail  = $true
                EnableSafeLinksForTeams  = $true
                EnableSafeLinksForOffice = $true
                TrackClicks              = $true
                AllowClickThrough        = $false
                ScanUrls                 = $true
                EnableForInternalSenders = $true
                DeliverMessageAfterScan  = $true
                DisableUrlRewrite        = $false
            }
            foreach ($k in $Override.Keys) { $policy[$k] = $Override[$k] }
            [pscustomobject]$policy
        }
    }

    BeforeEach {
        $script:presetRules = @()
        $script:customRules = @()
        $script:policies = @()
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'ATPProtectionPolicyRule' } { $script:presetRules }
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'SafeLinksRule' } { $script:customRules }
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'SafeLinksPolicy' } { $script:policies }
        $script:acceptedDomains = @(
            [pscustomobject]@{ Name = 'contoso.com'; DomainName = 'contoso.com'; IsCoExistenceDomain = $false }
            [pscustomobject]@{ Name = 'contoso.onmicrosoft.com'; DomainName = 'contoso.onmicrosoft.com'; IsCoExistenceDomain = $false }
            [pscustomobject]@{ Name = 'contoso.mail.onmicrosoft.com'; DomainName = 'contoso.mail.onmicrosoft.com'; IsCoExistenceDomain = $true }
        )
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'AcceptedDomain' } { $script:acceptedDomains }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes a turned-on Strict preset for all recipients' {
        $script:presetRules = @([pscustomobject]@{ Identity = 'Strict Preset Security Policy'; State = 'Enabled' })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate }
    }

    It 'fails a turned-off preset and no custom policy' {
        $script:presetRules = @([pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Disabled' })
        Test-MtCisSafeLink | Should -BeFalse
    }

    It 'fails when only Built-in protection exists' {
        Test-MtCisSafeLink | Should -BeFalse
    }

    It 'passes a compliant lower-priority custom policy when the priority 0 policy is weak' {
        $script:policies = @(
            New-SafeLinksPolicy -Name 'Weak' -Override @{ AllowClickThrough = $true }
            New-SafeLinksPolicy -Name 'Good'
        )
        $script:customRules = @(
            [pscustomobject]@{ Name = 'Weak rule'; SafeLinksPolicy = 'Weak'; State = 'Enabled'; Priority = 0 }
            [pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Enabled'; Priority = 1 }
        )
        Test-MtCisSafeLink | Should -BeTrue
    }

    It 'asks for investigation when the compliant custom policy is scoped to a group' {
        $script:policies = @(New-SafeLinksPolicy -Name 'Good')
        $script:customRules = @([pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Enabled'; Priority = 0; SentToMemberOf = @('pilot@contoso.com') })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
    }

    It 'asks for investigation when a preset applies to all recipients except a group' {
        $script:presetRules = @([pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Enabled'; ExceptIfSentToMemberOf = @('vip@contoso.com') })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -like '*Limited by ExceptIfSentToMemberOf*' }
    }

    It 'passes without investigation when the custom rule names every accepted domain' {
        $script:policies = @(New-SafeLinksPolicy -Name 'Good')
        $script:customRules = @([pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Enabled'; Priority = 0; RecipientDomainIs = @('contoso.com', 'contoso.onmicrosoft.com') })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate -and $Result -like '*All recipients \(every accepted domain\)*' }
    }

    It 'asks for investigation when the custom rule leaves out an accepted domain' {
        $script:policies = @(New-SafeLinksPolicy -Name 'Good')
        $script:customRules = @([pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Enabled'; Priority = 0; RecipientDomainIs = @('contoso.com') })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -like '*Limited by RecipientDomainIs*' }
    }

    It 'asks for investigation when a rule that names every accepted domain also has an exception' {
        $script:policies = @(New-SafeLinksPolicy -Name 'Good')
        $script:customRules = @([pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Enabled'; Priority = 0; RecipientDomainIs = @('contoso.com', 'contoso.onmicrosoft.com'); ExceptIfSentTo = @('ceo@contoso.com') })
        Test-MtCisSafeLink | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
    }

    It 'fails a custom policy that rewrites no URLs' {
        $script:policies = @(New-SafeLinksPolicy -Name 'NoRewrite' -Override @{ DisableUrlRewrite = $true })
        $script:customRules = @([pscustomobject]@{ Name = 'Rule'; SafeLinksPolicy = 'NoRewrite'; State = 'Enabled'; Priority = 0 })
        Test-MtCisSafeLink | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*DisableUrlRewrite*' }
    }

    It 'fails a compliant custom policy whose rule is turned off' {
        $script:policies = @(New-SafeLinksPolicy -Name 'Good')
        $script:customRules = @([pscustomobject]@{ Name = 'Good rule'; SafeLinksPolicy = 'Good'; State = 'Disabled'; Priority = 0 })
        Test-MtCisSafeLink | Should -BeFalse
    }
}
