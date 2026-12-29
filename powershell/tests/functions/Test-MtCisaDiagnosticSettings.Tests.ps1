BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue

    $script:createdAzRestStub = -not (Get-Command Invoke-AzRest -ErrorAction SilentlyContinue)
    if ($script:createdAzRestStub) {
        function global:Invoke-AzRest {
            [CmdletBinding()]
            param([string] $Method, [string] $Path, [string] $Uri)
            $null = $PSBoundParameters
        }
    }

    function Invoke-LogCheck {
        param([string] $Id = 'CISA.MS.AAD.4.1', [hashtable] $Parameter = @{})

        $config = @{ Environment = @{ Enforce = @{ Service = $false; License = $false } } }
        @(Invoke-MtTest -Id $Id -Config $config -Parameter $Parameter)[0]
    }

    $script:categories = @(
        'AuditLogs', 'SignInLogs', 'RiskyUsers', 'UserRiskEvents', 'NonInteractiveUserSignInLogs',
        'ServicePrincipalSignInLogs', 'ADFSSignInLogs', 'RiskyServicePrincipals', 'ServicePrincipalRiskEvents',
        'EnrichedOffice365AuditLogs', 'MicrosoftGraphActivityLogs', 'ManagedIdentitySignInLogs'
    )

    function New-DiagnosticSetting {
        param($RiskyUsers = $true, $AuditLogs = $true)

        $logs = foreach ($name in $script:categories) {
            $enabled = $true
            if ($name -eq 'RiskyUsers') { $enabled = $RiskyUsers }
            if ($name -eq 'AuditLogs') { $enabled = $AuditLogs }
            @{ category = $name; enabled = $enabled }
        }
        @{ properties = @{ logs = $logs } }
    }
}

AfterAll {
    if ($script:createdAzRestStub) { Remove-Item -Path function:Invoke-AzRest }
}

Describe 'Issue 2963 - Entra diagnostic settings' {
    BeforeEach {
        Clear-MtGraphCache
        $script:catalog = @{ value = @($script:categories | ForEach-Object { @{ name = $_; properties = @{ categoryType = 'Logs' } } }) }
        $script:settings = @{ value = @((New-DiagnosticSetting)) }
        $script:categoryStatus = 200
        $script:invalidJson = $false
        $script:settingsStatus = 200
        Mock Invoke-AzRest -ModuleName Maester {
            if ($Path -like 'subscriptions*') {
                return [pscustomobject]@{ StatusCode = 200; Content = '{"value":[]}' }
            }
            if ($Path -like '*/diagnosticSettingsCategories?api-version=*') {
                return [pscustomobject]@{ StatusCode = $script:categoryStatus; Content = ($script:catalog | ConvertTo-Json -Depth 6) }
            }
            if ($Path -like '*/diagnosticSettings?api-version=*') {
                $body = if ($script:invalidJson) { '{' } else { $script:settings | ConvertTo-Json -Depth 6 }
                return [pscustomobject]@{ StatusCode = $script:settingsStatus; Content = $body }
            }
            throw "Unexpected request: $Path"
        }
    }

    Context '<Id>' -ForEach @(@{ Id = 'CISA.MS.AAD.4.1' }, @{ Id = 'DISA.V-270227' }) {
        It 'passes with one setting that enables every category' {
            (Invoke-LogCheck $Id).Result | Should -Be 'Passed'
        }

        It 'escapes category names only in Markdown when <Case>' -ForEach @(
            @{ Case = 'the catalog is empty'; Empty = $true; Names = 'AuditLogs, Custom_Logs' }
            @{ Case = 'one category is unavailable'; Empty = $false; Names = 'Custom_Logs' }
        ) {
            if ($Empty) { $script:catalog.value = @() }
            $row = Invoke-LogCheck $Id -Parameter @{ RequiredLogCategories = @('AuditLogs', 'Custom_Logs') }
            $row.Result | Should -Be 'Skipped'
            $row.ReasonDetail | Should -Match "Required log categories unavailable: $Names\."
            $row.ResultDetail.SkippedReason | Should -Be $row.ReasonDetail
            $row.ResultDetail.TestResult | Should -Match 'Custom\\_Logs'
        }

        It 'returns <Expected> when RiskyUsers is <Case> across two settings' -ForEach @(
            @{ Case = 'false, false'; First = $false; Second = $false; Expected = 'Failed' }
            @{ Case = 'false, true';  First = $false; Second = $true;  Expected = 'Passed' }
            @{ Case = 'true, false';  First = $true;  Second = $false; Expected = 'Passed' }
            @{ Case = 'null, null';   First = $null;  Second = $null;  Expected = 'Error' }
            @{ Case = 'false, null';  First = $false; Second = $null;  Expected = 'Error' }
            @{ Case = 'true, null';   First = $true;  Second = $null;  Expected = 'Error' }
        ) {
            $script:settings.value = @((New-DiagnosticSetting $First), (New-DiagnosticSetting $Second $false))
            $row = Invoke-LogCheck $Id
            $row.Result | Should -Be $Expected -Because $row.ReasonDetail
            if ($Expected -eq 'Failed') { $row.ResultDetail.TestResult | Should -Match 'RiskyUsers.*Fail' }
        }
    }

    It 'fails if an offered, required category is missing from every setting' {
        $script:settings.value[0].properties.logs = @($script:settings.value[0].properties.logs | Where-Object category -NE 'AuditLogs')
        (Invoke-LogCheck).Result | Should -Be 'Failed'
    }

    It 'names an unavailable required category instead of passing' {
        $row = Invoke-LogCheck -Parameter @{ RequiredLogCategories = @('AuditLogz') }
        $row.Result | Should -Be 'Skipped'
        $row.ReasonDetail | Should -Match 'AuditLogz'
    }

    It 'keeps a known failure visible alongside an unavailable category' {
        $script:settings.value = @((New-DiagnosticSetting $false))
        $row = Invoke-LogCheck -Parameter @{ RequiredLogCategories = @('RiskyUsers', 'AuditLogz') }
        $row.Result | Should -Be 'Failed'
        $row.ResultDetail.TestResult | Should -Match 'AuditLogz.*Unavailable'
    }

    It 'skips an empty category list' {
        $script:catalog.value = @()
        (Invoke-LogCheck).Result | Should -Be 'Skipped'
    }

    It 'names the requested categories when the category list is empty' {
        $script:catalog.value = @()
        $row = Invoke-LogCheck -Parameter @{ RequiredLogCategories = @('AuditLogs', 'CustomLogs') }
        $row.Result | Should -Be 'Skipped'
        $row.ReasonDetail | Should -Match 'AuditLogs, CustomLogs'
    }

    It 'fails when no diagnostic settings exist' {
        $script:settings.value = @()
        $row = Invoke-LogCheck
        $row.Result | Should -Be 'Failed'
        $row.ResultDetail.TestResult | Should -Match 'No diagnostic settings'
    }

    It 'distinguishes access denied from other errors for <Endpoint> HTTP <Status>' -ForEach @(
        @{ Endpoint = 'categories'; Status = 403; Expected = 'Skipped' }
        @{ Endpoint = 'settings';   Status = 401; Expected = 'Skipped' }
        @{ Endpoint = 'categories'; Status = 500; Expected = 'Error' }
        @{ Endpoint = 'settings';   Status = 500; Expected = 'Error' }
    ) {
        if ($Endpoint -eq 'categories') { $script:categoryStatus = $Status } else { $script:settingsStatus = $Status }
        $row = Invoke-LogCheck
        $row.Result | Should -Be $Expected
        if ($Expected -eq 'Skipped') { $row.ResultDetail.TestSkipped | Should -Be 'NotAuthorized' }
    }

    It 'rejects <Case> even with an enabled setting' -ForEach @(
        @{ Case = 'invalid JSON'; Change = { $script:invalidJson = $true } }
        @{ Case = 'missing settings'; Change = { $script:settings = @{} } }
        @{ Case = 'a nameless category'; Change = { $script:catalog.value += @{ properties = @{ categoryType = 'Logs' } } } }
        @{ Case = 'missing categories'; Change = { $script:catalog = @{} } }
        @{ Case = 'a partial catalog'; Change = { $script:catalog.nextLink = 'next' } }
        @{ Case = 'a partial settings page'; Change = { $script:settings.nextLink = 'next' } }
        @{ Case = 'unreadable logs'; Change = { $script:settings.value += @{ properties = @{} } } }
        @{ Case = 'a string flag'; Change = { $script:settings.value = @((New-DiagnosticSetting 'false')) } }
    ) {
        & $Change
        (Invoke-LogCheck).Result | Should -Be 'Error'
    }

    It 'shares the session cache between CISA.MS.AAD.4.1 and DISA.V-270227' {
        (Invoke-LogCheck 'CISA.MS.AAD.4.1').Result | Should -Be 'Passed'
        (Invoke-LogCheck 'DISA.V-270227').Result | Should -Be 'Passed'
        Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly -ParameterFilter {
            $Path -like '*/diagnosticSettings*'
        }
    }
}

Describe 'Test-MtIntuneDiagnosticSettings (MT.1100)' {
    BeforeEach {
        Clear-MtGraphCache
    }

    It 'passes when AuditLogs is enabled and reuses the session cache across repeated runs' {
        Mock Invoke-AzRest -ModuleName Maester {
            [pscustomobject]@{
                StatusCode = 200
                Content    = '{"value":[{"name":"intune-law","properties":{"workspaceId":"/sub/rg/law","logs":[{"category":"AuditLogs","enabled":true}]}}]}'
            }
        }

        (Invoke-LogCheck 'MT.1100').Result | Should -Be 'Passed'
        (Invoke-LogCheck 'DISA.V-267334').Result | Should -Be 'Passed'
        Should -Invoke Invoke-AzRest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Path -like '*microsoft.intune/diagnosticSettings*'
        }
    }

    It 'fails when no Intune diagnostic setting enables AuditLogs' {
        Mock Invoke-AzRest -ModuleName Maester {
            [pscustomobject]@{
                StatusCode = 200
                Content    = '{"value":[{"name":"intune-law","properties":{"workspaceId":"/sub/rg/law","logs":[{"category":"OperationalLogs","enabled":true}]}}]}'
            }
        }

        (Invoke-LogCheck 'MT.1100').Result | Should -Be 'Failed'
    }

    It 'skips when Azure returns 403 and errors on HTTP 500' {
        Mock Invoke-AzRest -ModuleName Maester {
            [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed"}}' }
        }
        (Invoke-LogCheck 'MT.1100').Result | Should -Be 'Skipped'

        Mock Invoke-AzRest -ModuleName Maester {
            [pscustomobject]@{ StatusCode = 500; Content = '{"error":{"code":"InternalServerError"}}' }
        }
        (Invoke-LogCheck 'MT.1100').Result | Should -Be 'Error'
    }
}
