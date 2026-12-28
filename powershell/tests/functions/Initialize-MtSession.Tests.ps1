Describe 'Initialize-MtSession' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        $script:savedPortalUrl = InModuleScope Maester { $__MtSession.AdminPortalUrl }
    }

    AfterAll {
        InModuleScope Maester -Parameters @{ Saved = $script:savedPortalUrl } { param($Saved) $__MtSession.AdminPortalUrl = $Saved }
    }

    It 'starts a run in BleuCloud without portal links to another cloud' {
        Mock Get-MgContext -ModuleName Maester { [pscustomobject]@{ Environment = 'BleuCloud' } }

        { InModuleScope Maester { Initialize-MtSession } } | Should -Not -Throw

        InModuleScope Maester { $__MtSession.AdminPortalUrl } | Should -BeOfType [hashtable]
        InModuleScope Maester { $__MtSession.AdminPortalUrl.Count } | Should -Be 0
    }

    It 'uses the portals of <Environment>' -ForEach @(
        @{ Environment = 'Global'; Entra = 'https://entra.microsoft.com/' }
        @{ Environment = 'USGov'; Entra = 'https://entra.microsoft.us/' }
        @{ Environment = 'China'; Entra = 'https://entra.microsoft.cn/' }
    ) {
        Mock Get-MgContext -ModuleName Maester { [pscustomobject]@{ Environment = $Environment } }

        InModuleScope Maester { Initialize-MtSession }

        InModuleScope Maester { $__MtSession.AdminPortalUrl.Entra } | Should -Be $Entra
    }
}
