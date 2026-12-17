Describe 'MT.1024 impacted-resource markdown' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtEntraRecommendation

        function New-Mt1024Instance {
            param(
                [int]$OpenCount,
                [int]$CompletedCount
            )

            $resources = @()
            for ($i = 0; $i -lt $OpenCount; $i++) {
                $guid = [guid]::NewGuid().Guid
                $resources += [pscustomobject]@{
                    status        = 'active'
                    displayName   = "open-user-$i"
                    portalUrl     = "https://entra.microsoft.com/#view/Microsoft_AAD_IAM/UserProfileMenuBlade/~/profile/userId/$guid"
                    addedDateTime = '2026-12-01T00:00:00Z'
                }
            }
            for ($i = 0; $i -lt $CompletedCount; $i++) {
                $guid = [guid]::NewGuid().Guid
                $resources += [pscustomobject]@{
                    status        = 'completedBySystem'
                    displayName   = "completed-user-$i"
                    portalUrl     = "https://entra.microsoft.com/#view/Microsoft_AAD_IAM/UserProfileMenuBlade/~/profile/userId/$guid"
                    addedDateTime = '2026-12-01T00:00:00Z'
                }
            }

            [pscustomobject]@{
                Severity = 'Medium'
                Data     = [pscustomobject]@{
                    id                 = 'tenant_mfaRegistrationV2'
                    displayName        = 'MFA registration'
                    status             = 'active'
                    recommendationType = 'mfaRegistrationV2'
                    insights           = ''
                    actionSteps        = @()
                    benefits           = ''
                    remediationImpact  = ''
                    impactedResources  = $resources
                }
            }
        }

        function Get-Mt1024UserObjects {
            param([string]$Markdown)

            $objects = InModuleScope Maester -Parameters @{ Markdown = $Markdown } {
                param($Markdown)
                Get-MtAffectedObjectFromMarkdown -Markdown $Markdown -TestId 'MT.1024'
            }
            @($objects | Where-Object { $_.Type -eq 'User' })
        }
    }

    BeforeEach {
        $script:TestResult = $null
        Mock -ModuleName Maester Get-MtLicenseInformation { return 'P2' }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)
            $script:TestResult = $Result
        }
    }

    It 'links only open resources and leaves completed resources as plain text' {
        $instance = New-Mt1024Instance -OpenCount 3 -CompletedCount 2

        Test-MtEntraRecommendation -Instance $instance | Should -BeFalse

        $users = Get-Mt1024UserObjects -Markdown $script:TestResult
        $users.Count | Should -Be 3
        $script:TestResult | Should -Match 'completed-user-0'
        $script:TestResult | Should -Not -Match '\[completed-user-0\]\('
        $script:TestResult | Should -Not -Match '\[completed-user-1\]\('
    }

    It 'caps open-resource links and summarizes the remaining count' {
        $instance = New-Mt1024Instance -OpenCount 55 -CompletedCount 0

        Test-MtEntraRecommendation -Instance $instance | Should -BeFalse

        $users = Get-Mt1024UserObjects -Markdown $script:TestResult
        $users.Count | Should -Be 50
        $script:TestResult | Should -Match 'and 5 more open resources \(not linked\)'
    }
}
