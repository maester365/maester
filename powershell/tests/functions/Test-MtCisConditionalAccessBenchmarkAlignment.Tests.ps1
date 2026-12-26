Describe 'CIS Conditional Access benchmark alignment' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name @(
            'Test-MtCisGeographicAccessControl',
            'Test-MtCisBlockLegacyAuthentication',
            'Test-MtCisSignInRiskPolicy',
            'Test-MtCisBlockAuthenticationTransfer',
            'Test-MtCisUserRiskPolicy',
            'Test-MtCisBlockDeviceCodeFlow',
            'Test-MtCisPeriodicReauthentication',
            'Test-MtCisAdminSignInFrequency',
            'Test-MtCisTokenProtection',
            'Test-MtCisMfaStrengthForEveryUser',
            'Test-MtCisPhishingResistantMfaForEveryUser',
            'Test-MtAsdMfaAllUsers',
            'Test-MtCisPhishingResistantMfaForAdmin',
            'Test-MtCisBlockMediumHighSignInRisk',
            'Test-MtCisManagedDeviceForAuthentication',
            'Test-MtCisManagedDeviceForSecurityInfo'
        )
        # Global Administrator, Privileged Role Administrator and User Administrator: the assigned roles of the fixture.
        $script:adminRoleIds = @('62e90394-69f5-4237-9190-012177145e10', 'e8611ab8-c189-46e8-94e1-60213ab1f814', 'fe930be7-5e62-47db-91af-98c3a49a38b1')

        function New-TestPolicy {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
            param(
                [string[]] $IncludeUsers = @('All'),
                [string[]] $IncludeRoles = @(),
                [string[]] $IncludeApplications = @('All'),
                [string[]] $IncludeUserActions = @(),
                [string[]] $ExcludeApplications = @(),
                [string[]] $IncludeLocations = @(),
                [string[]] $ExcludeLocations = @(),
                [string[]] $BuiltInControls = @(),
                [string[]] $AllowedCombinations = @(),
                [switch] $IncludeAuthenticationStrength,
                [string[]] $Platforms = @(),
                [string[]] $ClientAppTypes = @(),
                [string[]] $SignInRiskLevels = @(),
                [string[]] $TransferMethods = @(),
                [string[]] $UserRiskLevels = @(),
                [string] $AuthenticationStrengthId = 'strength-id',
                [object] $SignInFrequency = $null,
                [string] $PersistentBrowserMode,
                [string] $AuthenticationStrengthPolicyType = 'custom',
                [string[]] $IncludeGroups = @(),
                [string] $ApplicationFilterMode,
                [ValidateSet('AND', 'OR')]
                [string] $GrantOperator = 'OR'
            )

            $authenticationStrength = if ($AllowedCombinations.Count -gt 0 -or $IncludeAuthenticationStrength) {
                [PSCustomObject]@{ id = $AuthenticationStrengthId; policyType = $AuthenticationStrengthPolicyType; allowedCombinations = $AllowedCombinations }
            } else {
                $null
            }

            [PSCustomObject]@{
                displayName = 'Test policy'
                state = 'enabled'
                conditions = [PSCustomObject]@{
                    users = [PSCustomObject]@{
                        includeUsers = $IncludeUsers
                        includeRoles = $IncludeRoles
                        includeGroups = $IncludeGroups
                        excludeUsers = @()
                        excludeGroups = @()
                        excludeRoles = @()
                    }
                    applications = [PSCustomObject]@{
                        includeApplications = $IncludeApplications
                        includeUserActions = $IncludeUserActions
                        excludeApplications = $ExcludeApplications
                        applicationFilter = if ($ApplicationFilterMode) { [PSCustomObject]@{ mode = $ApplicationFilterMode; rule = 'device.displayName -eq "x"' } } else { $null }
                    }
                    locations = [PSCustomObject]@{
                        includeLocations = $IncludeLocations
                        excludeLocations = $ExcludeLocations
                    }
                    platforms = [PSCustomObject]@{
                        includePlatforms = $Platforms
                        excludePlatforms = @()
                    }
                    clientAppTypes = $ClientAppTypes
                    userRiskLevels = $UserRiskLevels
                    signInRiskLevels = $SignInRiskLevels
                    insiderRiskLevels = @()
                    authenticationFlows = [PSCustomObject]@{ transferMethods = $TransferMethods }
                    devices = [PSCustomObject]@{ deviceFilter = [PSCustomObject]@{ rule = $null } }
                }
                grantControls = [PSCustomObject]@{
                    operator = $GrantOperator
                    builtInControls = $BuiltInControls
                    authenticationStrength = $authenticationStrength
                    termsOfUse = @()
                    customAuthenticationFactors = @()
                }
                sessionControls = [PSCustomObject]@{
                    secureSignInSession = [PSCustomObject]@{ isEnabled = $true }
                    signInFrequency = $SignInFrequency
                    persistentBrowser = if ($PersistentBrowserMode) { [PSCustomObject]@{ isEnabled = $true; mode = $PersistentBrowserMode } } else { $null }
                }
            }
        }
    }

    BeforeEach {
        $script:policy = $null
        $script:namedLocations = @([PSCustomObject]@{
                '@odata.type' = '#microsoft.graph.countryNamedLocation'
                id = 'country-location'
            })
        $script:trustedLocationIds = @('trusted-location')

        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $script:policy }
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $script:namedLocations }
        Mock -ModuleName Maester Get-MtTrustedNamedLocationId { return $script:trustedLocationIds }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
        # CIS v8 5.2.2.4 and 5.2.2.5: the assigned administrative roles. By default three built-in roles with tenant-wide assignments.
        $script:adminScope = [PSCustomObject]@{
            RoleIds         = $script:adminRoleIds
            RoleNames       = @{}
            Principals      = @()
            EligibleChecked = $true
        }
        Mock -ModuleName Maester Get-MtCisAssignedAdministratorScope { return $script:adminScope }
    }

    Context 'CIS.M365.5.2.2.15 geographic exclusions' {
        It 'fails an all-location block policy without an exclusion' {
            $script:policy = New-TestPolicy -IncludeLocations @('All') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeFalse
        }

        It 'passes an all-location block policy that excludes AllTrusted' {
            $script:policy = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('AllTrusted') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
        }

        It 'fails a country-only block policy without a trusted-location exclusion' {
            $script:policy = New-TestPolicy -IncludeLocations @('country-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeFalse
        }

        It 'passes a country-only block policy with a trusted-location exclusion' {
            $script:policy = New-TestPolicy -IncludeLocations @('country-location') -ExcludeLocations @('trusted-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
        }

        It 'passes a block policy for an untrusted IP location with a trusted-location exclusion' {
            $script:namedLocations += [PSCustomObject]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = 'untrusted-ip'; isTrusted = $false }
            $script:policy = New-TestPolicy -IncludeLocations @('untrusted-ip') -ExcludeLocations @('trusted-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
        }

        It 'passes for investigation when the permitted location is a country' {
            $script:policy = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('country-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
        }

        It 'names the permitted country and marks the policy row for investigation' {
            $script:namedLocations[0] | Add-Member -NotePropertyName displayName -NotePropertyValue 'Allowed countries'
            $script:policy = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('country-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*| Allowed countries |*| 🔍 Investigate |*' -and $Result -notlike '*✅ Pass*' }
        }

        It 'leaves out policies without a location condition' {
            $blocking = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('AllTrusted') -BuiltInControls @('block')
            $riskOnly = New-TestPolicy -SignInRiskLevels @('high') -BuiltInControls @('block')
            $riskOnly.displayName = 'Risk only'
            $riskOnly.conditions.locations = $null
            $script:policy = @($blocking, $riskOnly)

            Test-MtCisGeographicAccessControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -notlike '*Risk only*' }
        }

        It 'passes without investigation when only trusted locations are permitted' {
            $script:policy = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('AllTrusted') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate }
        }

        It 'fails a policy that includes only AllTrusted' {
            $script:policy = New-TestPolicy -IncludeLocations @('AllTrusted') -ExcludeLocations @('trusted-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeFalse
        }

        It 'fails a policy that excludes an application' {
            $script:policy = New-TestPolicy -IncludeLocations @('All') -ExcludeLocations @('AllTrusted') -ExcludeApplications @('application-id') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeFalse
        }

        It 'fails a block policy that includes a trusted IP location' {
            $script:namedLocations += [PSCustomObject]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = 'trusted-ip'; isTrusted = $true }
            $script:policy = New-TestPolicy -IncludeLocations @('trusted-ip') -ExcludeLocations @('trusted-location') -BuiltInControls @('block')

            Test-MtCisGeographicAccessControl | Should -BeFalse
        }
    }

    Context 'CIS v8 Conditional Access checks without resource exclusions' {
        It 'CIS.M365.5.2.2.3 passes a legacy authentication block without exclusions' {
            $script:policy = New-TestPolicy -ClientAppTypes @('exchangeActiveSync', 'other') -BuiltInControls @('block')

            Test-MtCisBlockLegacyAuthentication | Should -BeTrue
        }

        It 'CIS.M365.5.2.2.3 fails when an application is excluded' {
            $script:policy = New-TestPolicy -ClientAppTypes @('exchangeActiveSync', 'other') -ExcludeApplications @('application-id') -BuiltInControls @('block')

            Test-MtCisBlockLegacyAuthentication | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*excludes applications: application-id*' }
        }

        It 'CIS.M365.5.2.2.3 fails when an application filter excludes applications (CIS v8 does not mention filters; same intent)' {
            $script:policy = New-TestPolicy -ClientAppTypes @('exchangeActiveSync', 'other') -ApplicationFilterMode 'exclude' -BuiltInControls @('block')

            Test-MtCisBlockLegacyAuthentication | Should -BeFalse
        }

        It 'CIS.M365.5.2.2.3 passes when an application filter includes applications' {
            $script:policy = New-TestPolicy -ClientAppTypes @('exchangeActiveSync', 'other') -ApplicationFilterMode 'include' -BuiltInControls @('block')

            Test-MtCisBlockLegacyAuthentication | Should -BeTrue
        }

        It 'CIS.M365.5.2.2.7 fails when an application is excluded' {
            $script:policy = New-TestPolicy -SignInRiskLevels @('medium', 'high') -ExcludeApplications @('application-id') -BuiltInControls @('block')

            Test-MtCisSignInRiskPolicy | Should -BeFalse
        }

        It 'CIS.M365.5.2.2.7 passes a block for medium and high sign-in risk' {
            $script:policy = New-TestPolicy -SignInRiskLevels @('medium', 'high') -BuiltInControls @('block')

            Test-MtCisSignInRiskPolicy | Should -BeTrue
        }

        It 'CIS.M365.5.2.2.17 fails when an application is excluded' {
            $script:policy = New-TestPolicy -TransferMethods @('authenticationTransfer') -ExcludeApplications @('application-id') -BuiltInControls @('block')

            Test-MtCisBlockAuthenticationTransfer | Should -BeFalse
        }

        It 'CIS.M365.5.2.2.17 passes a block without exclusions and lists excluded users' {
            $script:policy = New-TestPolicy -TransferMethods @('authenticationTransfer') -BuiltInControls @('block')
            $script:policy.conditions.users.excludeUsers = @('break-glass-id')

            Test-MtCisBlockAuthenticationTransfer | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*users: break-glass-id*' }
        }
    }

    Context 'CIS.M365.5.2.2.6 risk remediation for high user risk' {
        BeforeEach {
            $script:everyTime = [PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'everyTime' }
        }

        It 'passes risk remediation with the built-in MFA strength, AND and every time' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('riskRemediation') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -GrantOperator AND -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeTrue
        }

        It 'passes when medium is selected together with high' {
            $script:policy = New-TestPolicy -UserRiskLevels @('medium', 'high') -BuiltInControls @('riskRemediation') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004' -GrantOperator AND -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeTrue
        }

        It 'fails the v7 shape: password change and MFA' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('mfa', 'passwordChange') -GrantOperator AND -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeFalse
        }

        It 'fails risk remediation that is combined with password change or MFA' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('riskRemediation', 'passwordChange') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -GrantOperator AND -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*No password change or MFA control*' }
        }

        It 'fails a custom authentication strength' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('riskRemediation') -IncludeAuthenticationStrength -AuthenticationStrengthId 'custom-strength' -GrantOperator AND -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeFalse
        }

        It 'fails the OR operator' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('riskRemediation') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -GrantOperator OR -SignInFrequency $script:everyTime

            Test-MtCisUserRiskPolicy | Should -BeFalse
        }

        It 'fails when an application is excluded' {
            $script:policy = New-TestPolicy -UserRiskLevels @('high') -BuiltInControls @('riskRemediation') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -GrantOperator AND -SignInFrequency $script:everyTime -ExcludeApplications @('application-id')

            Test-MtCisUserRiskPolicy | Should -BeFalse
        }
    }

    Context 'CIS v8 Conditional Access checks with documented resource exclusions' {
        It 'CIS.M365.5.2.2.12 passes without investigation when nothing is excluded' {
            $script:policy = New-TestPolicy -TransferMethods @('deviceCodeFlow') -BuiltInControls @('block')

            Test-MtCisBlockDeviceCodeFlow | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate }
        }

        It 'CIS.M365.5.2.2.12 asks for investigation when Device Registration Service is excluded' {
            $script:policy = New-TestPolicy -TransferMethods @('deviceCodeFlow') -BuiltInControls @('block') -ExcludeApplications @('01cb2876-7ebd-4aa4-9cc9-d28bd4d359a9')

            Test-MtCisBlockDeviceCodeFlow | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -like '*01cb2876-7ebd-4aa4-9cc9-d28bd4d359a9*' }
        }

        It 'CIS.M365.5.2.2.12 fails a policy that does not include all users' {
            $script:policy = New-TestPolicy -IncludeUsers @('user-id') -TransferMethods @('deviceCodeFlow') -BuiltInControls @('block')

            Test-MtCisBlockDeviceCodeFlow | Should -BeFalse
        }

        It 'CIS.M365.5.2.2.13 asks for investigation for 7 days with an excluded application' {
            $script:policy = New-TestPolicy -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'days'; value = 7 }) -ExcludeApplications @('application-id')

            Test-MtCisPeriodicReauthentication | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
        }

        It 'CIS.M365.5.2.2.13 counts a policy whose risk levels are null as one without a risk condition' {
            $script:policy = New-TestPolicy -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'days'; value = 7 })
            $script:policy.conditions.signInRiskLevels = $null
            $script:policy.conditions.userRiskLevels = $null

            Test-MtCisPeriodicReauthentication | Should -BeTrue
        }

        It 'CIS.M365.5.2.2.13 fails 8 days' {
            $script:policy = New-TestPolicy -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'days'; value = 8 })

            Test-MtCisPeriodicReauthentication | Should -BeFalse
        }

        It 'CIS.M365.5.2.2.13 passes 20 hours and every time' {
            $script:policy = New-TestPolicy -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'hours'; value = 20 })
            Test-MtCisPeriodicReauthentication | Should -BeTrue

            $script:policy = New-TestPolicy -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'everyTime' })
            Test-MtCisPeriodicReauthentication | Should -BeTrue
        }
    }

    Context 'CIS.M365.5.2.2.1 MFA strength for all users (CIS v8)' {
        It 'passes the built-in Multifactor authentication strength' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -AuthenticationStrengthPolicyType 'builtIn'

            Test-MtCisMfaStrengthForEveryUser | Should -BeTrue
        }

        It 'fails a policy that only requires multifactor authentication' {
            $script:policy = New-TestPolicy -BuiltInControls @('mfa')

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
        }

        It 'fails a custom authentication strength' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId 'custom-strength'

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
        }

        It 'names a custom authentication strength by its display name' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId 'custom-strength'
            $script:policy.grantControls.authenticationStrength | Add-Member -NotePropertyName displayName -NotePropertyValue 'Contoso MFA'

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*| Contoso MFA (custom) |*' -and $Result -notlike '*custom-strength*' }
        }

        It 'fails when an application is excluded' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000003' -ExcludeApplications @('application-id')

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
        }

        It 'fails a strength combined with another grant control under OR' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -BuiltInControls @('compliantDevice') -GrantOperator OR

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
        }

        It 'fails a policy narrowed to a platform' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -Platforms @('windows')

            Test-MtCisMfaStrengthForEveryUser | Should -BeFalse
        }
    }

    Context 'CIS.M365.5.2.2.2 phishing-resistant MFA strength for all users (CIS v8)' {
        It 'passes a strength that allows only phishing-resistant methods' {
            $script:policy = New-TestPolicy -AllowedCombinations @('windowsHelloForBusiness', 'fido2', 'x509CertificateMultiFactor')

            Test-MtCisPhishingResistantMfaForEveryUser | Should -BeTrue
        }

        It 'fails a strength that also allows another method' {
            $script:policy = New-TestPolicy -AllowedCombinations @('fido2', 'microsoftAuthenticatorPush,password')

            Test-MtCisPhishingResistantMfaForEveryUser | Should -BeFalse
        }

        It 'fails a strength without allowed combinations' {
            $script:policy = New-TestPolicy -IncludeAuthenticationStrength

            Test-MtCisPhishingResistantMfaForEveryUser | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Phishing-resistant methods only*' }
        }

        It 'fails when not all users are included' {
            $script:policy = New-TestPolicy -IncludeUsers @('user-id') -AllowedCombinations @('fido2')

            Test-MtCisPhishingResistantMfaForEveryUser | Should -BeFalse
        }

        It 'fails when an application is excluded' {
            $script:policy = New-TestPolicy -AllowedCombinations @('fido2') -ExcludeApplications @('application-id')

            Test-MtCisPhishingResistantMfaForEveryUser | Should -BeFalse
        }
    }

    Context 'ASD.ISM-1504 (CIS.M365.5.2.2.2 up to v7) application exclusions' {
        It 'passes an MFA policy for all users and all apps' {
            $script:policy = New-TestPolicy -BuiltInControls @('mfa')

            Test-MtAsdMfaAllUsers | Should -BeTrue
        }

        It 'fails an MFA policy whose application filter excludes applications' {
            $script:policy = New-TestPolicy -BuiltInControls @('mfa') -ApplicationFilterMode 'exclude'

            Test-MtAsdMfaAllUsers | Should -BeFalse
        }

        It 'fails when a non-exempt application is excluded' {
            $script:policy = New-TestPolicy -BuiltInControls @('mfa') -ExcludeApplications @('00000002-0000-0ff1-ce00-000000000000')

            Test-MtAsdMfaAllUsers | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Result -like '*00000002-0000-0ff1-ce00-000000000000*' -and $Result -like '*No excluded applications*'
            }
        }

        It 'allows Microsoft Rights Management Services to be excluded' {
            $script:policy = New-TestPolicy -BuiltInControls @('mfa') -ExcludeApplications @('00000012-0000-0000-c000-000000000000')

            Test-MtAsdMfaAllUsers | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Result -like '*Microsoft Rights Management Services (00000012-0000-0000-c000-000000000000)*' -and
                $Result -like '*Microsoft Rights Management Services is the only permitted application exclusion*'
            }
        }
    }

    Context 'CIS.M365.5.2.2.9 managed device' {
        It 'passes when a compliant device is required' {
            $script:policy = New-TestPolicy -BuiltInControls @('compliantDevice', 'domainJoinedDevice')

            Test-MtCisManagedDeviceForAuthentication | Should -BeTrue
        }

        It 'fails when only a hybrid joined device is required' {
            $script:policy = New-TestPolicy -BuiltInControls @('domainJoinedDevice')

            Test-MtCisManagedDeviceForAuthentication | Should -BeFalse
        }

        It 'asks for investigation when the policy excludes an application (documented resource exclusions)' {
            $script:policy = New-TestPolicy -BuiltInControls @('compliantDevice') -ExcludeApplications @('application-id')

            Test-MtCisManagedDeviceForAuthentication | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate -and $Result -like '*application-id*' }
        }
    }

    Context 'CIS.M365.5.2.2.10 managed device for security information' {
        It 'passes when a compliant device is required' {
            $script:policy = New-TestPolicy -IncludeUserActions @('urn:user:registersecurityinfo') -BuiltInControls @('compliantDevice')

            Test-MtCisManagedDeviceForSecurityInfo | Should -BeTrue
        }

        It 'fails when only a hybrid joined device is required' {
            $script:policy = New-TestPolicy -IncludeUserActions @('urn:user:registersecurityinfo') -BuiltInControls @('domainJoinedDevice')

            Test-MtCisManagedDeviceForSecurityInfo | Should -BeFalse
        }

        It 'passes when compliant and hybrid joined devices are combined with OR' {
            $script:policy = New-TestPolicy -IncludeUserActions @('urn:user:registersecurityinfo') -BuiltInControls @('compliantDevice', 'domainJoinedDevice') -GrantOperator 'OR'

            Test-MtCisManagedDeviceForSecurityInfo | Should -BeTrue
        }

        It 'fails when compliant and hybrid joined devices are combined with AND' {
            $script:policy = New-TestPolicy -IncludeUserActions @('urn:user:registersecurityinfo') -BuiltInControls @('compliantDevice', 'domainJoinedDevice') -GrantOperator 'AND'

            Test-MtCisManagedDeviceForSecurityInfo | Should -BeFalse
        }
    }

    Context 'CIS.M365.5.2.2.16 token protection user scope' {
        BeforeAll {
            $script:requiredApps = @(
                '00000002-0000-0ff1-ce00-000000000000',
                '00000003-0000-0ff1-ce00-000000000000',
                'cc15fd57-2c6c-4117-a88c-83b1d56b4bbe'
            )
        }

        It 'fails when includeUsers is None' {
            $script:policy = New-TestPolicy -IncludeUsers @('None') -IncludeApplications $script:requiredApps -Platforms @('windows') -ClientAppTypes @('mobileAppsAndDesktopClients')

            Test-MtCisTokenProtection | Should -BeFalse
        }

        It 'passes with a selected user scope and the required apps' {
            $script:policy = New-TestPolicy -IncludeUsers @('user-id') -IncludeApplications $script:requiredApps -Platforms @('windows') -ClientAppTypes @('mobileAppsAndDesktopClients')

            Test-MtCisTokenProtection | Should -BeTrue
        }
    }

    Context 'CIS.M365.5.2.2.5 phishing-resistant methods' {
        It 'passes when the allowed combinations contain an approved subset' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -AllowedCombinations @('fido2')

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeTrue
        }

        It 'fails when the allowed combinations contain another method' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -AllowedCombinations @('fido2', 'passwordlessMfa')

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeFalse
        }

        It 'passes with Investigate when an application is excluded (CIS v8 allows documented exclusions)' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -ExcludeApplications @('application-id') -AllowedCombinations @('fido2')

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
                $Investigate -and $Result -like '*application-id*'
            }
        }

        It 'passes the built-in Phishing-resistant MFA strength' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004' -AuthenticationStrengthPolicyType 'builtIn'

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeTrue
        }

        It 'fails a built-in strength other than Phishing-resistant MFA' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -AllowedCombinations @('fido2') -AuthenticationStrengthId '00000000-0000-0000-0000-000000000002' -AuthenticationStrengthPolicyType 'builtIn'

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeFalse
        }

        It 'fails MFA and a strength combined with OR' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -AllowedCombinations @('fido2') -BuiltInControls @('mfa') -GrantOperator OR

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeFalse
        }

        It 'fails when a built-in role with an assignment is not included' {
            $script:adminScope.RoleIds = @($script:adminRoleIds) + 'b5a8dcf3-09d5-43a9-a639-8e29ef291470'
            $script:adminScope.RoleNames = @{ 'b5a8dcf3-09d5-43a9-a639-8e29ef291470' = 'Knowledge Administrator' }
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -AllowedCombinations @('fido2')

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Knowledge Administrator*' }
        }

        It 'skips when no role assignment was read' {
            $script:adminScope.RoleIds = @()
            $script:policy = New-TestPolicy -IncludeUsers @('someone') -IncludeAuthenticationStrength -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' }
        }

        It 'fails when no allowed combinations are configured' {
            $script:policy = New-TestPolicy -IncludeRoles $script:adminRoleIds -IncludeAuthenticationStrength

            Test-MtCisPhishingResistantMfaForAdmin | Should -BeFalse
        }
    }

    Context 'CIS.M365.5.2.2.4 sign-in frequency for assigned administrators' {
        BeforeEach {
            $script:fourHours = [PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'hours'; value = 4 }
            $script:adminScope.Principals = @([PSCustomObject]@{ Id = 'custom-admin'; Type = '#microsoft.graph.user'; Name = 'custom@contoso.com'; Role = 'Custom role' })
        }

        It 'passes when the roles and the custom role holder are included' {
            $script:policy = New-TestPolicy -IncludeUsers @('custom-admin') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeTrue
        }

        It 'passes when the custom role holder is a nested member of an included group' {
            Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { return @([PSCustomObject]@{ id = 'custom-admin' }) }
            $script:policy = New-TestPolicy -IncludeUsers @() -IncludeGroups @('admins-group') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate }
            # Read in pages of 999 IDs (Graph's default page is 100).
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $RelativeUri -eq 'groups/admins-group/transitiveMembers' -and $QueryParameters['$top'] -eq '999' -and $Select -contains 'id' }
        }

        It 'fails when the custom role holder is not included' {
            Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { return @([PSCustomObject]@{ id = 'someone-else' }) }
            $script:policy = New-TestPolicy -IncludeUsers @() -IncludeGroups @('admins-group') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*custom\@contoso.com*' }
        }

        It 'asks for investigation when the members of an included group cannot be read' {
            Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { throw 'Forbidden' }
            $script:policy = New-TestPolicy -IncludeUsers @() -IncludeGroups @('admins-group') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
        }

        It 'fails when the custom role holder is only in an included group that no longer exists' {
            Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'groups/*' } { throw 'Request_ResourceNotFound: Resource ''deleted-group'' does not exist.' }
            $script:policy = New-TestPolicy -IncludeUsers @() -IncludeGroups @('deleted-group') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { -not $Investigate -and $Result -like '*role holders not included: custom\@contoso.com*' }
        }

        It 'fails when browser sessions stay persistent' {
            $script:policy = New-TestPolicy -IncludeUsers @('custom-admin') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'always'

            Test-MtCisAdminSignInFrequency | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Persistent browser disabled*' }
        }

        It 'skips when no role assignment was read' {
            $script:adminScope.RoleIds = @()
            $script:adminScope.Principals = @()
            $script:policy = New-TestPolicy -IncludeUsers @('someone') -SignInFrequency $script:fourHours -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' }
        }

        It 'fails 5 hours' {
            $script:policy = New-TestPolicy -IncludeUsers @('custom-admin') -IncludeRoles $script:adminRoleIds -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'hours'; value = 5 }) -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeFalse
        }

        It 'passes every time (stricter than CIS v8)' {
            $script:policy = New-TestPolicy -IncludeUsers @('custom-admin') -IncludeRoles $script:adminRoleIds -SignInFrequency ([PSCustomObject]@{ isEnabled = $true; frequencyInterval = 'everyTime' }) -PersistentBrowserMode 'never'

            Test-MtCisAdminSignInFrequency | Should -BeTrue
        }

        It 'fails when an application is excluded' {
            $script:policy = New-TestPolicy -IncludeUsers @('custom-admin') -IncludeRoles $script:adminRoleIds -SignInFrequency $script:fourHours -PersistentBrowserMode 'never' -ExcludeApplications @('application-id')

            Test-MtCisAdminSignInFrequency | Should -BeFalse
        }
    }

    Context 'CIS.M365.5.2.2.8 application exclusions' {
        It 'passes when medium and high sign-in risk are blocked without application exclusions' {
            $script:policy = New-TestPolicy -SignInRiskLevels @('medium', 'high') -BuiltInControls @('block')

            Test-MtCisBlockMediumHighSignInRisk | Should -BeTrue
        }

        It 'fails when an application is excluded' {
            $script:policy = New-TestPolicy -SignInRiskLevels @('medium', 'high') -ExcludeApplications @('application-id') -BuiltInControls @('block')

            Test-MtCisBlockMediumHighSignInRisk | Should -BeFalse
        }

        It 'fails when an application filter excludes applications' {
            $script:policy = New-TestPolicy -SignInRiskLevels @('medium', 'high') -ApplicationFilterMode 'exclude' -BuiltInControls @('block')

            Test-MtCisBlockMediumHighSignInRisk | Should -BeFalse
        }
    }
}
