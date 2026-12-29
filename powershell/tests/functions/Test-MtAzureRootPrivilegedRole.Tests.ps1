BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Test-MtAzureRootPrivilegedRole

    function New-RootAssignment ($RoleId, $PrincipalId = 'principal') {
        [pscustomobject]@{ properties = [pscustomobject]@{
                principalId      = $PrincipalId
                roleDefinitionId = "/providers/Microsoft.Authorization/roleDefinitions/$RoleId"
            } }
    }
    $readerRoleId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
}

Describe 'MT.1321 privileged roles at the root scope' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
        Mock -ModuleName Maester Get-MtDirectoryObjects { 'Matching principal' }
        $script:response = [pscustomobject]@{ value = @() }
        Mock -ModuleName Maester Invoke-MtAzureRequest { $script:response }
    }

    It 'passes when the assignment list is empty' {
        Test-MtAzureRootPrivilegedRole | Should -BeTrue
    }

    It 'passes when root scope has only a Reader assignment' {
        $script:response = [pscustomobject]@{ value = @(New-RootAssignment $readerRoleId) }

        Test-MtAzureRootPrivilegedRole | Should -BeTrue
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 0 -Exactly
    }

    It 'fails on <Role>' -ForEach @(
        @{ Role = 'Contributor'; RoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c' }
        @{ Role = 'Owner'; RoleId = '8E3AF657-A8FF-443C-A75C-2FE8C4BCB635' }
        @{ Role = 'Role Based Access Control Administrator'; RoleId = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168' }
        @{ Role = 'User Access Administrator'; RoleId = '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' }
    ) {
        $script:response = [pscustomobject]@{ value = @(
                New-RootAssignment $readerRoleId 'reader'
                New-RootAssignment $RoleId 'admin'
            )
        }

        Test-MtAzureRootPrivilegedRole | Should -BeFalse
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 1 -Exactly
        Should -Invoke Get-MtDirectoryObjects -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            @($ObjectId).Count -eq 1 -and $ObjectId[0] -eq 'admin'
        }
    }

    It 'lists each role of a principal that holds two' {
        $script:response = [pscustomobject]@{ value = @(
                New-RootAssignment 'b24988ac-6180-42a0-ab88-20f7382dd24c' 'admin'
                New-RootAssignment '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' 'admin'
            )
        }

        Test-MtAzureRootPrivilegedRole | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*2 privileged*Matching principal - Contributor*Matching principal - Owner*'
        }
    }

    It 'skips as not authorized when <Label>' -ForEach @(
        @{ Label = 'the request is refused'; Response = $null }
        @{ Label = 'a later page is refused'; Response = [pscustomobject]@{ value = @(); nextLink = 'https://management.azure.com/page2' } }
    ) {
        $script:response = $Response

        Test-MtAzureRootPrivilegedRole | Should -Be $null
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $SkippedBecause -eq 'NotAuthorized' }
    }

    It 'does not pass when the response <Label>' -ForEach @(
        @{ Label = 'has a null assignment list'; Response = [pscustomobject]@{ value = $null } }
        @{ Label = 'has no value property'; Response = [pscustomobject]@{} }
    ) {
        $script:response = $Response

        { Test-MtAzureRootPrivilegedRole } | Should -Throw '*no list of role assignments*'
    }

    It 'does not pass when an assignment lacks its role definition ID' {
        $script:response = [pscustomobject]@{ value = @([pscustomobject]@{ properties = [pscustomobject]@{ principalId = 'unknown' } }) }

        { Test-MtAzureRootPrivilegedRole } | Should -Throw '*no role definition ID*'
    }
}
