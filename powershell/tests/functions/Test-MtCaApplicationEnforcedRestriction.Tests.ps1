Describe 'Test-MtCaApplicationEnforcedRestriction (MT.1019)' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCaApplicationEnforcedRestriction

        function New-BaselineCompliantDevicePolicy {
            param(
                [string] $DisplayName = 'Require compliant device for all users',
                [string] $State = 'enabled',
                [string[]] $IncludeApps = @('All'),
                [string[]] $ExcludeApps = @(),
                [string[]] $ClientAppTypes = @('all'),
                [object] $Platforms = $null,
                [object] $Locations = $null,
                [object] $Devices = $null,
                [string[]] $SignInRiskLevels = @(),
                [string] $Operator = 'OR',
                [string[]] $BuiltInControls = @('compliantDevice'),
                [object] $AuthenticationStrength = $null
            )
            [pscustomobject]@{
                id            = 'policy-baseline-1'
                displayName   = $DisplayName
                state         = $State
                conditions    = [pscustomobject]@{
                    users            = [pscustomobject]@{ includeUsers = @('All') }
                    applications     = [pscustomobject]@{ includeApplications = $IncludeApps; excludeApplications = $ExcludeApps }
                    clientAppTypes   = $ClientAppTypes
                    platforms        = $Platforms
                    locations        = $Locations
                    devices          = $Devices
                    signInRiskLevels = $SignInRiskLevels
                    userRiskLevels   = @()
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
        @{ Label = 'browser + mobileAppsAndDesktopClients with all platforms'; Policy = @{ ClientAppTypes = @('browser', 'mobileAppsAndDesktopClients'); Platforms = [pscustomobject]@{ includePlatforms = @('all'); excludePlatforms = @() } } }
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
        @{ Label = 'restricted to Windows platform only'; Policy = @{ Platforms = [pscustomobject]@{ includePlatforms = @('windows'); excludePlatforms = @() } } }
        @{ Label = 'excludes a platform'; Policy = @{ Platforms = [pscustomobject]@{ includePlatforms = @('all'); excludePlatforms = @('iOS') } } }
        @{ Label = 'excludes trusted locations'; Policy = @{ Locations = [pscustomobject]@{ includeLocations = @('All'); excludeLocations = @('AllTrusted') } } }
        @{ Label = 'uses a device filter'; Policy = @{ Devices = [pscustomobject]@{ deviceFilter = [pscustomobject]@{ mode = 'exclude'; rule = 'device.trustType -eq "ServerAD"' } } } }
        @{ Label = 'scoped to risky sign-ins only'; Policy = @{ SignInRiskLevels = @('high') } }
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
}
