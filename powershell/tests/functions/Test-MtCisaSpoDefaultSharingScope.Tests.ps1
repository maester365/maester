BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue

    function Invoke-SharingScopeCheck {
        $config = @{ Environment = @{ Enforce = @{ Service = $false; License = $false } } }
        @(Invoke-MtTest -Id 'CISA.MS.SHAREPOINT.2.1' -Config $config)[0]
    }

    $script:success = 'Well done. DefaultSharingLinkType is Direct, which is what this check reads, following ScubaGear.'
}

Describe 'CISA.MS.SHAREPOINT.2.1 - default sharing link scope' {
    BeforeEach {
        $script:tenant = $null
        Mock Get-MtSpo -ModuleName Maester { $script:tenant }
    }

    It 'scores <Legacy> with SharePoint <Core> and OneDrive <Drive> as <Expected>' -ForEach @(
        @{ Legacy = 'Direct'; Core = 'SpecificPeople'; Drive = 'SpecificPeople'; Expected = 'Passed'; Notes = '' }
        @{ Legacy = 'Direct'; Core = 'Organization'; Drive = 'SpecificPeople'; Expected = 'Passed'; Notes = 'SharePoint' }
        @{ Legacy = 'Direct'; Core = 'SpecificPeople'; Drive = 'Organization'; Expected = 'Passed'; Notes = 'OneDrive' }
        @{ Legacy = 'Direct'; Core = 'Anyone'; Drive = 'SpecificPeople'; Expected = 'Passed'; Notes = 'SharePoint' }
        @{ Legacy = 'Direct'; Core = 'SpecificPeople'; Drive = 'Anyone'; Expected = 'Passed'; Notes = 'OneDrive' }
        @{ Legacy = 'Internal'; Core = 'SpecificPeople'; Drive = 'SpecificPeople'; Expected = 'Failed'; Notes = 'Both' }
        @{ Legacy = 'AnonymousAccess'; Core = 'SpecificPeople'; Drive = 'SpecificPeople'; Expected = 'Failed'; Notes = 'Both' }
        @{ Legacy = 'None'; Core = 'SpecificPeople'; Drive = 'SpecificPeople'; Expected = 'Failed'; Notes = 'Both' }
        @{ Legacy = 'Internal'; Core = 'Organization'; Drive = 'Organization'; Expected = 'Failed'; Notes = '' }
        @{ Legacy = 'Direct'; Core = 'Uninitialized'; Drive = 'Uninitialized'; Expected = 'Passed'; Notes = '' }
        @{ Legacy = 'Internal'; Core = 'Uninitialized'; Drive = 'Uninitialized'; Expected = 'Failed'; Notes = '' }
        @{ Legacy = 'None'; Core = 'Uninitialized'; Drive = 'Uninitialized'; Expected = 'Failed'; Notes = '' }
        @{ Legacy = 'None'; Core = 'Anyone'; Drive = 'Organization'; Expected = 'Failed'; Notes = 'Both' }
        @{ Legacy = 'Direct'; Core = 'Organization'; Drive = 'Anyone'; Expected = 'Passed'; Notes = 'Both' }
    ) {
        $script:tenant = [pscustomobject]@{
            DefaultSharingLinkType = $Legacy
            CoreDefaultShareLinkScope = $Core
            CoreDefaultLinkToExistingAccess = $false
            OneDriveDefaultShareLinkScope = $Drive
            OneDriveDefaultLinkToExistingAccess = $false
        }

        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be $Expected
        $message = if ($Expected -eq 'Passed') { $script:success } else { "DefaultSharingLinkType is $Legacy. ScubaGear requires Direct." }
        if ($Notes -in 'Both', 'SharePoint') {
            $message += " SharePoint has its own default link scope set to $Core, which this check does not evaluate."
        }
        if ($Notes -in 'Both', 'OneDrive') {
            $message += " OneDrive has its own default link scope set to $Drive, which this check does not evaluate."
        }
        $row.ResultDetail.TestResult.Trim() | Should -Be $message
        Should -Invoke Get-MtSpo -ModuleName Maester -Times 1 -Exactly
    }

    It 'reports existing access for <Service> even with scope <Scope>' -ForEach @(
        @{ Service = 'SharePoint'; Scope = 'SpecificPeople'; Other = 'SpecificPeople' }
        @{ Service = 'OneDrive'; Scope = 'Anyone'; Other = 'SpecificPeople' }
        @{ Service = 'SharePoint'; Scope = 'Anyone'; Other = 'Uninitialized' }
        @{ Service = 'SharePoint'; Scope = $null; Other = 'SpecificPeople' }
        @{ Service = 'OneDrive'; Scope = $null; Other = 'SpecificPeople' }
    ) {
        $script:tenant = [pscustomobject]@{
            DefaultSharingLinkType = 'Direct'
            CoreDefaultShareLinkScope = if ($Service -eq 'SharePoint') { $Scope } else { $Other }
            CoreDefaultLinkToExistingAccess = $Service -eq 'SharePoint'
            OneDriveDefaultShareLinkScope = if ($Service -eq 'OneDrive') { $Scope } else { $Other }
            OneDriveDefaultLinkToExistingAccess = $Service -eq 'OneDrive'
        }

        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be 'Passed'
        $row.ResultDetail.TestResult | Should -Match "$Service defaults to links for people with existing access"
        $row.ResultDetail.TestResult | Should -Not -Match 'default link scope set to Anyone'
        if ($Scope -eq 'Anyone') {
            $row.ResultDetail.TestResult | Should -Match 'overrides the configured scope of Anyone'
        }
        if ($null -eq $Scope) {
            $message = "$script:success $Service defaults to links for people with existing access, which this check does not evaluate."
            $row.ResultDetail.TestResult.Trim() | Should -Be "$message The default link scope for $Service is unavailable."
        }
    }

    It 'does not score Loop settings when the global value is <Legacy>' -ForEach @(
        @{ Legacy = 'Direct'; CoreLoop = 'Organization'; DriveLoop = 'Uninitialized'; Expected = 'Passed' }
        @{ Legacy = 'Internal'; CoreLoop = 'SpecificPeople'; DriveLoop = 'SpecificPeople'; Expected = 'Failed' }
    ) {
        $script:tenant = [pscustomobject]@{
            DefaultSharingLinkType = $Legacy
            CoreDefaultShareLinkScope = 'SpecificPeople'
            CoreDefaultLinkToExistingAccess = $false
            OneDriveDefaultShareLinkScope = 'SpecificPeople'
            OneDriveDefaultLinkToExistingAccess = $false
            CoreLoopDefaultSharingLinkScope = $CoreLoop
            OneDriveLoopDefaultSharingLinkScope = $DriveLoop
        }
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be $Expected
        $row.ResultDetail.TestResult | Should -Not -Match 'Loop'
    }

    It 'keeps the global verdict and identifies missing evidence for <Case>' -ForEach @(
        @{ Case = 'legacy Direct only'; Properties = @{ DefaultSharingLinkType = 'Direct' }; Expected = 'Passed'; Detail = 'SharePoint.*OneDrive' }
        @{ Case = 'legacy Internal only'; Properties = @{ DefaultSharingLinkType = 'Internal' }; Expected = 'Failed'; Detail = 'SharePoint.*OneDrive' }
        @{ Case = 'OneDrive only'; Properties = @{ DefaultSharingLinkType = 'Direct'; OneDriveDefaultShareLinkScope = 'Organization'; OneDriveDefaultLinkToExistingAccess = $false }; Expected = 'Passed'; Detail = 'SharePoint.*OneDrive.*Organization' }
        @{ Case = 'SharePoint only'; Properties = @{ DefaultSharingLinkType = 'Direct'; CoreDefaultShareLinkScope = 'SpecificPeople'; CoreDefaultLinkToExistingAccess = $false }; Expected = 'Passed'; Detail = 'OneDrive' }
    ) {
        $script:tenant = [pscustomobject]$Properties
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be $Expected
        $row.ResultDetail.TestResult | Should -Match $Detail
    }

    It 'reports incomplete SharePoint evidence for scope <Scope> and existing access <Existing>' -ForEach @(
        @{ Scope = 'SpecificPeople'; Existing = $null; Other = 'SpecificPeople'; Detail = 'SpecificPeople' }
        @{ Scope = $null; Existing = $false; Other = 'Uninitialized'; Detail = 'unavailable' }
        @{ Scope = 'FutureScope'; Existing = $false; Other = 'SpecificPeople'; Detail = 'unavailable' }
        @{ Scope = 'Organization'; Existing = $null; Other = 'SpecificPeople'; Detail = 'Organization' }
    ) {
        $script:tenant = [pscustomobject]@{
            DefaultSharingLinkType = 'Direct'
            CoreDefaultShareLinkScope = $Scope
            CoreDefaultLinkToExistingAccess = $Existing
            OneDriveDefaultShareLinkScope = $Other
            OneDriveDefaultLinkToExistingAccess = $false
        }
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be 'Passed'
        $row.ResultDetail.TestResult | Should -Match "SharePoint.*$Detail"
        $row.ResultDetail.TestResult | Should -Match 'unavailable'
        $row.ResultDetail.TestResult | Should -Not -Match 'FutureScope|has its own default link scope'
    }

    It 'reports Error for <Case>' -ForEach @(
        @{ Case = 'missing global setting'; Properties = @{} }
        @{ Case = 'null global setting'; Properties = @{ DefaultSharingLinkType = $null } }
        @{ Case = 'unknown global setting'; Properties = @{ DefaultSharingLinkType = 'FutureLegacy' } }
        @{ Case = 'null tenant'; Properties = $null }
        @{ Case = 'empty tenant'; Properties = @{} }
    ) {
        if ($Case -like '*global setting') {
            $Properties.CoreDefaultShareLinkScope = $Properties.OneDriveDefaultShareLinkScope = 'SpecificPeople'
            $Properties.CoreDefaultLinkToExistingAccess = $Properties.OneDriveDefaultLinkToExistingAccess = $false
        }
        $script:tenant = [pscustomobject]$Properties
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be 'Error'
        $row.ReasonDetail | Should -Match 'DefaultSharingLinkType'
    }

    It 'recognizes a wrapped HTTP denial without relying on error text' {
        Mock Get-MtSpo -ModuleName Maester {
            $cause = [System.Net.Http.HttpRequestException]::new('Request failed', $null, [System.Net.HttpStatusCode]::Forbidden)
            throw [System.Exception]::new('Tenant read failed', $cause)
        }
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be 'Skipped'
        $row.ResultDetail.TestSkipped | Should -Be 'NotAuthorized'
    }

    It 'reports <Expected> on HTTP <Status>' -ForEach @(
        @{ Status = 401; Expected = 'Skipped' }
        @{ Status = 403; Expected = 'Skipped' }
        @{ Status = 503; Expected = 'Error' }
    ) {
        $script:statusCode = $Status
        Mock Get-MtSpo -ModuleName Maester {
            $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$script:statusCode)
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new("HTTP $script:statusCode", $response)
        }
        $row = Invoke-SharingScopeCheck
        $row.Result | Should -Be $Expected
        if ($Expected -eq 'Skipped') {
            $row.ResultDetail.TestSkipped | Should -Be 'NotAuthorized'
            $row.ResultDetail.TestResult | Should -Match 'Get-PnPTenant'
        } else {
            $row.ReasonDetail | Should -Match '503'
        }
    }
}
