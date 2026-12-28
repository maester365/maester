Describe 'CIS M365 v8.0.0 default cross-tenant access outbound (5.1.6.4, 5.1.6.5)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisCrossTenantDirectConnectOutboundBlocked, Test-MtCisCrossTenantCollaborationOutboundLimited

        function New-Setting {
            param([string] $AccessType, [string[]] $Targets)
            [pscustomobject]@{ accessType = $AccessType; targets = @($Targets | ForEach-Object { [pscustomobject]@{ target = $_; targetType = 'user' } }) }
        }
    }

    BeforeEach {
        $script:policy = [pscustomobject]@{
            b2bDirectConnectOutbound = [pscustomobject]@{ usersAndGroups = (New-Setting 'blocked' 'AllUsers'); applications = (New-Setting 'blocked' 'AllApplications') }
            b2bCollaborationOutbound = [pscustomobject]@{ usersAndGroups = (New-Setting 'allowed' 'AllUsers'); applications = (New-Setting 'allowed' 'AllApplications') }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:policy }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It '5.1.6.4 passes when direct connect is blocked for all users and applications' {
        Test-MtCisCrossTenantDirectConnectOutboundBlocked | Should -BeTrue
    }

    It '5.1.6.4 fails when users and groups are allowed (the default)' {
        $script:policy.b2bDirectConnectOutbound.usersAndGroups = New-Setting 'allowed' 'AllUsers'
        Test-MtCisCrossTenantDirectConnectOutboundBlocked | Should -BeFalse
    }

    It '5.1.6.4 fails when only some applications are blocked' {
        $script:policy.b2bDirectConnectOutbound.applications = New-Setting 'blocked' 'some-app'
        Test-MtCisCrossTenantDirectConnectOutboundBlocked | Should -BeFalse
    }

    It '5.1.6.5 fails the default (all users, all applications allowed)' {
        Test-MtCisCrossTenantCollaborationOutboundLimited | Should -BeFalse
    }

    It '5.1.6.5 passes Rights Management only' {
        $script:policy.b2bCollaborationOutbound.applications = New-Setting 'allowed' '00000012-0000-0000-c000-000000000000'
        Test-MtCisCrossTenantCollaborationOutboundLimited | Should -BeTrue
    }

    It '5.1.6.5 fails Rights Management plus another application' {
        $script:policy.b2bCollaborationOutbound.applications = New-Setting 'allowed' @('00000012-0000-0000-c000-000000000000', 'other-app')
        Test-MtCisCrossTenantCollaborationOutboundLimited | Should -BeFalse
    }

    It '5.1.6.5 passes all blocked' {
        $script:policy.b2bCollaborationOutbound = [pscustomobject]@{ usersAndGroups = (New-Setting 'blocked' 'AllUsers'); applications = (New-Setting 'blocked' 'AllApplications') }
        Test-MtCisCrossTenantCollaborationOutboundLimited | Should -BeTrue
    }
}
