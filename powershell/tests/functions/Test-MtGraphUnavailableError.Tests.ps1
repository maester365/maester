BeforeAll {
    Import-Module $PSScriptRoot/../../Maester.psd1 -Force
}

Describe 'Test-MtGraphUnavailableError' -Tag 'Unit' {
    It 'returns <Expected> for a <Form> status code of <StatusCode>' -ForEach @(
        @{ Form = 'string'; StatusCode = 'Forbidden'; Expected = $true }
        @{ Form = 'string'; StatusCode = 'NotFound'; Expected = $true }
        @{ Form = 'string'; StatusCode = 'TooManyRequests'; Expected = $false }
        @{ Form = 'integer'; StatusCode = 400; Expected = $true }
        @{ Form = 'integer'; StatusCode = 401; Expected = $true }
        @{ Form = 'integer'; StatusCode = 503; Expected = $false }
        @{ Form = 'enum'; StatusCode = [System.Net.HttpStatusCode]::Forbidden; Expected = $true }
        @{ Form = 'enum'; StatusCode = [System.Net.HttpStatusCode]::BadRequest; Expected = $true }
        @{ Form = 'enum'; StatusCode = [System.Net.HttpStatusCode]::ServiceUnavailable; Expected = $false }
    ) {
        $exception = [System.Exception]::new('Graph request failed.')
        $exception | Add-Member -NotePropertyName StatusCode -NotePropertyValue $StatusCode
        $errorRecord = [System.Management.Automation.ErrorRecord]::new($exception, 'GraphError', 'NotSpecified', $null)

        InModuleScope Maester -Parameters @{ ErrorRecord = $errorRecord } {
            Test-MtGraphUnavailableError -ErrorRecord $ErrorRecord
        } | Should -Be $Expected
    }

    It 'returns <Expected> for the message "<Message>"' -ForEach @(
        @{ Message = 'Response status code does not indicate success: Forbidden (Forbidden).'; Expected = $true }
        @{ Message = '404 Not Found'; Expected = $true }
        @{ Message = 'Resource not found for the segment plans. Request_ResourceNotFound'; Expected = $true }
        @{ Message = '429 Too Many Requests'; Expected = $false }
        @{ Message = 'Gateway timeout. Request id 7c403e1a-0000-0000-0000-000000000404.'; Expected = $false }
    ) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new([System.Exception]::new($Message), 'GraphError', 'NotSpecified', $null)

        InModuleScope Maester -Parameters @{ ErrorRecord = $errorRecord } {
            Test-MtGraphUnavailableError -ErrorRecord $ErrorRecord
        } | Should -Be $Expected
    }
}
