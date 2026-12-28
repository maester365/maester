Describe 'Test-MtCaApplicationEnforcedRestriction (MT.1019)' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCaApplicationEnforcedRestriction

        function New-BaselineCompliantDevicePolicy {
            param(
                [string] $DisplayName = 'Require compliant device for all users',
                [string] $State = 'enabled',
                [string[]] $ExcludeUsers = @(),
                [string[]] $ExcludeGroups = @(),
                [string[]] $ExcludeRoles = @(),
                [object] $ExcludeGuestsOrExternalUsers = $null,
                [string[]] $IncludeApps = @('All'),
                [string[]] $ExcludeApps = @(),
                [object] $ApplicationFilter = $null,
                [string[]] $ClientAppTypes = @('all'),
                [object] $Platforms = $null,
                [object] $Locations = $null,
                [object] $Devices = $null,
                [string[]] $SignInRiskLevels = @(),
                [object] $AuthenticationFlows = $null,
                [string] $Operator = 'OR',
                [string[]] $BuiltInControls = @('compliantDevice'),
                [object] $AuthenticationStrength = $null
            )
            [pscustomobject]@{
                id            = 'policy-baseline-1'
                displayName   = $DisplayName
                state         = $State
                conditions    = [pscustomobject]@{
                    users               = [pscustomobject]@{
                        includeUsers                 = @('All')
                        excludeUsers                 = $ExcludeUsers
                        excludeGroups                = $ExcludeGroups
                        excludeRoles                 = $ExcludeRoles
                        excludeGuestsOrExternalUsers = $ExcludeGuestsOrExternalUsers
                    }
                    applications        = [pscustomobject]@{
                        includeApplications = $IncludeApps
                        excludeApplications = $ExcludeApps
                        applicationFilter   = $ApplicationFilter
                    }
                    clientAppTypes      = $ClientAppTypes
                    platforms           = $Platforms
                    locations           = $Locations
                    devices             = $Devices
                    signInRiskLevels    = $SignInRiskLevels
                    userRiskLevels      = @()
                    authenticationFlows = $AuthenticationFlows
                }
                grantControls = [pscustomobject]@{
                    operator                    = $Operator
                    builtInControls             = $BuiltInControls
                    customAuthenticationFactors = @()
                    termsOfUse                  = @()
                    authenticationStrength      = $AuthenticationStrength
                }
                sessionControls = $null
            }
        }
    }

    BeforeEach {
        $script:capturedResult = $null
        Mock Add-MtTestResultDetail -ModuleName Maester {
            param($Description, $Result, $GraphObjects, $GraphObjectType)
            $null = $Description, $GraphObjectType
            $script:capturedResult = [pscustomobject]@{ Result = $Result; GraphObjects = $GraphObjects }
        }
    }

    It 'Passes when an enabled policy configures application-enforced restrictions for Office 365' {
        $policy = [pscustomobject]@{
            id              = 'policy-aer-1'
            displayName     = 'Use app enforced restrictions'
            state           = 'enabled'
            conditions      = [pscustomobject]@{
                users          = [pscustomobject]@{ includeUsers = @('All') }
                applications   = [pscustomobject]@{ includeApplications = @('Office365') }
                clientAppTypes = @('all')
            }
            sessionControls = [pscustomobject]@{
                applicationEnforcedRestrictions = [pscustomobject]@{ isEnabled = $true }
            }
        }
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($policy) }

        Test-MtCaApplicationEnforcedRestriction | Should -BeTrue
    }

    It 'Fails by default when only a compliant-device baseline exists, and notes the baseline and parameter' {
        $policy = New-BaselineCompliantDevicePolicy
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($policy) }

        Test-MtCaApplicationEnforcedRestriction | Should -BeFalse
        $script:capturedResult.Result | Should -Match 'AcceptCompliantDeviceBaseline'
        @($script:capturedResult.GraphObjects).Count | Should -Be 1
    }

    It 'Passes when AcceptCompliantDeviceBaseline is true and a baseline policy requires a compliant device (<Label>)' -ForEach @(
        @{ Label = 'single compliantDevice control with OR operator for All apps'; Policy = @{ IncludeApps = @('All'); Operator = 'OR'; BuiltInControls = @('compliantDevice') } }
        @{ Label = 'mfa AND compliantDevice for Office365'; Policy = @{ IncludeApps = @('Office365'); Operator = 'AND'; BuiltInControls = @('mfa', 'compliantDevice') } }
        @{ Label = 'all four explicit client app types with all platforms'; Policy = @{ ClientAppTypes = @('browser', 'mobileAppsAndDesktopClients', 'exchangeActiveSync', 'other'); Platforms = [pscustomobject]@{ includePlatforms = @('all'); excludePlatforms = @() } } }
    ) {
        $splat = $Policy
        $pol = New-BaselineCompliantDevicePolicy @splat
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()

        Test-MtCaApplicationEnforcedRestriction -AcceptCompliantDeviceBaseline $true | Should -BeTrue
        @($script:capturedResult.GraphObjects).Count | Should -Be 1
    }

    It 'Does not treat a scoped or weakened policy as a compliant-device baseline (<Label>)' -ForEach @(
        @{ Label = 'mfa OR compliantDevice allows unmanaged devices'; Policy = @{ Operator = 'OR'; BuiltInControls = @('mfa', 'compliantDevice') } }
        @{ Label = 'authenticationStrength OR compliantDevice allows unmanaged devices'; Policy = @{ Operator = 'OR'; BuiltInControls = @('compliantDevice'); AuthenticationStrength = [pscustomobject]@{ id = 'strength-1' } } }
        @{ Label = 'Office365 is excluded from All apps'; Policy = @{ IncludeApps = @('All'); ExcludeApps = @('Office365') } }
        @{ Label = 'SharePoint Online is excluded from All apps'; Policy = @{ IncludeApps = @('All'); ExcludeApps = @('00000003-0000-0ff1-ce00-000000000000') } }
        @{ Label = 'Exchange Online is excluded from All apps'; Policy = @{ IncludeApps = @('All'); ExcludeApps = @('00000002-0000-0ff1-ce00-000000000000') } }
        @{ Label = 'application filter excludes apps via custom attributes'; Policy = @{ IncludeApps = @('All'); ApplicationFilter = [pscustomobject]@{ mode = 'exclude'; rule = 'CustomSecurityAttribute.App_Tier -eq "Legacy"' } } }
        @{ Label = 'modern client app types only (missing legacy clients)'; Policy = @{ ClientAppTypes = @('browser', 'mobileAppsAndDesktopClients') } }
        @{ Label = 'excludes a user'; Policy = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111') } }
        @{ Label = 'excludes a group'; Policy = @{ ExcludeGroups = @('22222222-2222-2222-2222-222222222222') } }
        @{ Label = 'excludes a directory role'; Policy = @{ ExcludeRoles = @('62e90394-69f5-4237-9190-012177145e10') } }
        @{ Label = 'excludes guests or external users'; Policy = @{ ExcludeGuestsOrExternalUsers = [pscustomobject]@{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = $null } } }
        @{ Label = 'restricted to Windows platform only'; Policy = @{ Platforms = [pscustomobject]@{ includePlatforms = @('windows'); excludePlatforms = @() } } }
        @{ Label = 'excludes a platform'; Policy = @{ Platforms = [pscustomobject]@{ includePlatforms = @('all'); excludePlatforms = @('iOS') } } }
        @{ Label = 'excludes trusted locations'; Policy = @{ Locations = [pscustomobject]@{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } } }
        @{ Label = 'uses a device filter'; Policy = @{ Devices = [pscustomobject]@{ deviceFilter = [pscustomobject]@{ mode = 'exclude'; rule = 'device.trustType -eq "ServerAD"' } } } }
        @{ Label = 'scoped to risky sign-ins only'; Policy = @{ SignInRiskLevels = @('high') } }
        @{ Label = 'scoped to authentication flows (device code flow)'; Policy = @{ AuthenticationFlows = [pscustomobject]@{ transferMethods = 'deviceCodeFlow' } } }
        @{ Label = 'report-only policy is not enforced'; Policy = @{ State = 'enabledForReportingButNotEnforced' } }
    ) {
        $splat = $Policy
        $pol = New-BaselineCompliantDevicePolicy @splat
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()

        Test-MtCaApplicationEnforcedRestriction -AcceptCompliantDeviceBaseline $true | Should -BeFalse
    }

    It 'Binds AcceptCompliantDeviceBaseline through Invoke-MtTest -Parameter' {
        $pol = New-BaselineCompliantDevicePolicy
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()
        $config = [pscustomobject]@{
            Environment = [pscustomobject]@{ Enforce = [pscustomobject]@{ Service = $false; License = $false } }
        }

        $defaultRow = @(Invoke-MtTest -Id 'MT.1019' -Config $config)[0]
        $defaultRow.Result | Should -Be 'Failed'

        $overrideRow = @(Invoke-MtTest -Id 'MT.1019' -Config $config -Parameter @{ AcceptCompliantDeviceBaseline = $true })[0]
        $overrideRow.Result | Should -Be 'Passed'
    }

    It 'Accepts a baseline policy that excludes only configured EmergencyAccessAccounts (<Label>)' -ForEach @(
        @{
            Label             = 'single break-glass user'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        @{
            Label             = 'single break-glass group'
            Policy            = @{ ExcludeGroups = @('22222222-2222-2222-2222-222222222222') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '22222222-2222-2222-2222-222222222222'; Type = 'group' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '22222222-2222-2222-2222-222222222222'; DisplayName = 'Break Glass Group'; Type = 'group' })
        }
        @{
            Label             = 'both break-glass user and group'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111'); ExcludeGroups = @('22222222-2222-2222-2222-222222222222') }
            EmergencyConfig   = @(
                [pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' }
                [pscustomobject]@{ Id = '22222222-2222-2222-2222-222222222222'; Type = 'group' }
            )
            ResolvedEmergency = @(
                [pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' }
                [pscustomobject]@{ ObjectId = '22222222-2222-2222-2222-222222222222'; DisplayName = 'Break Glass Group'; Type = 'group' }
            )
        }
    ) {
        $splat = $Policy
        $pol = New-BaselineCompliantDevicePolicy @splat
        $resolved = $ResolvedEmergency
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()
        Mock Get-MtEmergencyAccessAccount -ModuleName Maester { $resolved }.GetNewClosure()

        Test-MtCaApplicationEnforcedRestriction -AcceptCompliantDeviceBaseline $true -EmergencyAccessAccounts $EmergencyConfig | Should -BeTrue
        @($script:capturedResult.GraphObjects).Count | Should -Be 1
    }

    It 'Rejects a baseline policy with non-emergency exclusions even when EmergencyAccessAccounts is configured (<Label>)' -ForEach @(
        @{
            Label             = 'break-glass user plus an unapproved user'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111', '33333333-3333-3333-3333-333333333333') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        @{
            Label             = 'break-glass user plus an unapproved group'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111'); ExcludeGroups = @('44444444-4444-4444-4444-444444444444') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        @{
            Label             = 'break-glass user excluded as a group (type mismatch)'
            Policy            = @{ ExcludeGroups = @('11111111-1111-1111-1111-111111111111') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        @{
            Label             = 'break-glass user plus legacy GuestsOrExternalUsers exclusion'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111', 'GuestsOrExternalUsers') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        @{
            Label             = 'break-glass user plus excluded directory role'
            Policy            = @{ ExcludeUsers = @('11111111-1111-1111-1111-111111111111'); ExcludeRoles = @('62e90394-69f5-4237-9190-012177145e10') }
            EmergencyConfig   = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
            ResolvedEmergency = @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
    ) {
        $splat = $Policy
        $pol = New-BaselineCompliantDevicePolicy @splat
        $resolved = $ResolvedEmergency
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()
        Mock Get-MtEmergencyAccessAccount -ModuleName Maester { $resolved }.GetNewClosure()

        Test-MtCaApplicationEnforcedRestriction -AcceptCompliantDeviceBaseline $true -EmergencyAccessAccounts $EmergencyConfig | Should -BeFalse
    }

    It 'Fails safe without throwing when EmergencyAccessAccounts resolution fails' {
        $pol = New-BaselineCompliantDevicePolicy -ExcludeUsers @('11111111-1111-1111-1111-111111111111')
        $emergencyConfig = @([pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' })
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()
        Mock Get-MtEmergencyAccessAccount -ModuleName Maester { throw 'Graph unavailable' }
        Mock Write-Warning -ModuleName Maester {}

        Test-MtCaApplicationEnforcedRestriction -AcceptCompliantDeviceBaseline $true -EmergencyAccessAccounts $emergencyConfig | Should -BeFalse
        Should -Invoke Write-Warning -ModuleName Maester -Times 1
    }

    It 'Binds EmergencyAccessAccounts from maester-config.json through Invoke-MtTest' {
        $pol = New-BaselineCompliantDevicePolicy -ExcludeUsers @('11111111-1111-1111-1111-111111111111')
        Mock Get-MtConditionalAccessPolicy -ModuleName Maester { @($pol) }.GetNewClosure()
        Mock Get-MtEmergencyAccessAccount -ModuleName Maester {
            @([pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; DisplayName = 'Break Glass 1'; Type = 'user' })
        }
        $config = [pscustomobject]@{
            Environment = [pscustomobject]@{ Enforce = [pscustomobject]@{ Service = $false; License = $false } }
            GlobalSettings = [pscustomobject]@{
                EmergencyAccessAccounts = @(
                    [pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'user' }
                )
            }
            TestSettings = @(
                [pscustomobject]@{
                    Id = 'MT.1019'
                    Parameters = [pscustomobject]@{ AcceptCompliantDeviceBaseline = $true }
                }
            )
        }

        $row = @(Invoke-MtTest -Id 'MT.1019' -Config $config)[0]
        $row.Result | Should -Be 'Passed'
    }
}
