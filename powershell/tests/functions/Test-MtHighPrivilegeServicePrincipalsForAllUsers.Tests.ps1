Describe 'Test-MtHighPrivilegeServicePrincipalsForAllUsers' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtHighPrivilegeServicePrincipalsForAllUsers
        $script:monitoredAppIds = @(
            '1950a258-227b-4e31-a9cf-717495945fc2'
            '04b07795-8ddb-461a-bbee-02f9e1bf7b46'
            '14d82eec-204b-4c2f-b7e8-296a70dab67e'
            'de8bc8b5-d9f9-48b1-a8ad-b748da725064'
            '1b730954-1685-4b74-9bfd-dac224a7b894'
            '12128f48-ec9e-42f0-b203-ea49fb6af367'
            'fb78d390-0c51-40cd-8e17-fdbfab77341b'
            '9bc3ab49-b65d-410a-85ad-de819febfddc'
            '9cee029c-6210-4654-90bb-17e6e9d36617'
        )

        function Get-TestServicePrincipal {
            param(
                [string] $AppId,
                [bool] $AssignmentRequired = $true,
                [bool] $AccountEnabled = $true
            )

            return [pscustomobject]@{
                id                        = "sp-$AppId"
                displayName               = "App $AppId"
                appId                     = $AppId
                appRoleAssignmentRequired = $AssignmentRequired
                accountEnabled            = $AccountEnabled
            }
        }
    }

    BeforeEach {
        $script:testResultMarkdown = $null

        Mock -ModuleName Maester Test-MtConnection { return $true }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)

            $script:testResultMarkdown = $Result
        }

        InModuleScope Maester {
            $__MtSession.AdminPortalUrl = @{
                Entra = 'https://entra.microsoft.us/'
            }
        }
    }

    It 'fails when a monitored first-party service principal is missing' {
        $servicePrincipals = $script:monitoredAppIds |
            Select-Object -Skip 1 |
            ForEach-Object { Get-TestServicePrincipal -AppId $_ }
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $servicePrincipals }

        Test-MtHighPrivilegeServicePrincipalsForAllUsers | Should -BeFalse
        $script:testResultMarkdown | Should -Match 'Service principal missing \(assignment not enforced\)'
        $script:testResultMarkdown | Should -Match 'Microsoft Azure PowerShell'
    }

    It 'passes when every monitored service principal requires assignment' {
        $servicePrincipals = $script:monitoredAppIds |
            ForEach-Object { Get-TestServicePrincipal -AppId $_ }
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $servicePrincipals }

        Test-MtHighPrivilegeServicePrincipalsForAllUsers | Should -BeTrue
        $script:testResultMarkdown | Should -Match 'Well done'
        $script:testResultMarkdown | Should -Match 'https://entra\.microsoft\.us/'
    }

    It 'fails when a disabled service principal does not require assignment' {
        $servicePrincipals = $script:monitoredAppIds |
            ForEach-Object { Get-TestServicePrincipal -AppId $_ }
        $servicePrincipals[0].appRoleAssignmentRequired = $false
        $servicePrincipals[0].accountEnabled = $false
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $servicePrincipals }

        Test-MtHighPrivilegeServicePrincipalsForAllUsers | Should -BeFalse
        $script:testResultMarkdown | Should -Match 'Disabled \(assignment not required\)'
    }

    It 'documents that the Azure CLI app also covers Azure Developer CLI' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtHighPrivilegeServicePrincipalsForAllUsers | Should -BeFalse
        $script:testResultMarkdown | Should -Match 'Azure Developer CLI'
    }
}

Describe 'Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds -AcceptDisabled (MT.1186, CIS M365 5.1.5.9)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtHighPrivilegeServicePrincipalsForAllUsers, Test-MtCisMicrosoftAdminAppAssignmentRequired
    }

    BeforeEach {
        $script:spns = @(
            [pscustomobject]@{ id = '1'; appId = '04b07795-8ddb-461a-bbee-02f9e1bf7b46'; displayName = 'Microsoft Azure CLI'; appRoleAssignmentRequired = $true; accountEnabled = $true }
            [pscustomobject]@{ id = '2'; appId = 'aebc6443-996d-45c2-90f0-388ff96faa56'; displayName = 'Visual Studio Code'; appRoleAssignmentRequired = $false; accountEnabled = $false }
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:spns }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'keeps today''s behaviour by default: a disabled service principal without assignment needs attention' {
        Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds '04b07795-8ddb-461a-bbee-02f9e1bf7b46', 'aebc6443-996d-45c2-90f0-388ff96faa56' | Should -BeFalse
    }

    It 'accepts a disabled service principal with -AcceptDisabled' {
        Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds '04b07795-8ddb-461a-bbee-02f9e1bf7b46', 'aebc6443-996d-45c2-90f0-388ff96faa56' -AcceptDisabled | Should -BeTrue
    }

    It 'still fails an enabled service principal without assignment with -AcceptDisabled' {
        $script:spns[1].accountEnabled = $true
        Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds '04b07795-8ddb-461a-bbee-02f9e1bf7b46', 'aebc6443-996d-45c2-90f0-388ff96faa56' -AcceptDisabled | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Needs attention*aebc6443-996d-45c2-90f0-388ff96faa56*Open to all users*' }
    }

    It 'fails an application in -MonitoredAppIds that has no service principal' {
        Test-MtHighPrivilegeServicePrincipalsForAllUsers -MonitoredAppIds '04b07795-8ddb-461a-bbee-02f9e1bf7b46', '872cd9fa-d31f-45e0-9eab-6e460a02d1f1' -AcceptDisabled | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*872cd9fa-d31f-45e0-9eab-6e460a02d1f1*Service principal missing*' }
    }

    It 'CIS 5.1.5.9 checks the eleven CIS applications' {
        Test-MtCisMicrosoftAdminAppAssignmentRequired | Should -BeFalse
        $cisIds = '04b07795-8ddb-461a-bbee-02f9e1bf7b46', '1950a258-227b-4e31-a9cf-717495945fc2', '9bc3ab49-b65d-410a-85ad-de819febfddc', '90f610bf-206d-4950-b61d-37fa6fd1b224', '1b730954-1685-4b74-9bfd-dac224a7b894', 'fb78d390-0c51-40cd-8e17-fdbfab77341b', '12128f48-ec9e-42f0-b203-ea49fb6af367', '872cd9fa-d31f-45e0-9eab-6e460a02d1f1', '04f0c124-f2bc-4f59-8241-bf6df9866bbd', 'aebc6443-996d-45c2-90f0-388ff96faa56', '14d82eec-204b-4c2f-b7e8-296a70dab67e'
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $r = $Result; @($cisIds | Where-Object { $r -notlike "*$_*" }).Count -eq 0 -and $Result -notlike '*de8bc8b5-d9f9-48b1-a8ad-b748da725064*' }
    }

    It 'CIS 5.1.5.9 passes when every listed application requires assignment or is disabled' {
        $ids = '04b07795-8ddb-461a-bbee-02f9e1bf7b46', '1950a258-227b-4e31-a9cf-717495945fc2', '9bc3ab49-b65d-410a-85ad-de819febfddc', '90f610bf-206d-4950-b61d-37fa6fd1b224', '1b730954-1685-4b74-9bfd-dac224a7b894', 'fb78d390-0c51-40cd-8e17-fdbfab77341b', '12128f48-ec9e-42f0-b203-ea49fb6af367', '872cd9fa-d31f-45e0-9eab-6e460a02d1f1', '04f0c124-f2bc-4f59-8241-bf6df9866bbd', 'aebc6443-996d-45c2-90f0-388ff96faa56', '14d82eec-204b-4c2f-b7e8-296a70dab67e'
        $script:spns = @($ids | ForEach-Object { [pscustomobject]@{ id = $_; appId = $_; displayName = "app $_"; appRoleAssignmentRequired = ($_ -ne '04f0c124-f2bc-4f59-8241-bf6df9866bbd'); accountEnabled = ($_ -ne '04f0c124-f2bc-4f59-8241-bf6df9866bbd') } })
        Test-MtCisMicrosoftAdminAppAssignmentRequired | Should -BeTrue
    }
}
