BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
}

Describe 'Get-MtDirectoryObjects' -Tag 'Unit' {
    It 'answers a repeated lookup from the session cache' {
        InModuleScope Maester {
            Clear-MtGraphCache
            Mock Get-MgContext { [pscustomobject]@{ Environment = 'Global'; TenantId = 'tenant' } }
            Mock Get-MgEnvironment { [pscustomobject]@{ GraphEndpoint = 'https://graph.microsoft.com' } }
            Mock Invoke-MtGraphTransport { [pscustomobject]@{ id = 'a'; displayName = 'Admin' } }

            (Get-MtDirectoryObjects -ObjectId 'a').displayName | Should -Be 'Admin'
            (Get-MtDirectoryObjects -ObjectId 'a', 'a').displayName | Should -Be 'Admin'

            Should -Invoke Invoke-MtGraphTransport -Times 1 -Exactly
        }
    }

    It 'lists a deleted object by id next to the ones it found' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'a'; displayName = 'Admin' } }

            $markdown = Get-MtDirectoryObjects -ObjectId 'a', 'deleted' -AsMarkdown

            $markdown | Should -BeLike '*Admin*deleted (not found in Entra ID*'
            $markdown | Should -Not -BeLike '*a (not found*'
        }
    }

    It 'leaves out an object that does not exist' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { throw 'Response status code does not indicate success: 404 (Not Found).' }

            Get-MtDirectoryObjects -ObjectId 'deleted' | Should -BeNullOrEmpty
            Get-MtDirectoryObjects -ObjectId 'deleted' -AsMarkdown | Should -BeLike '*deleted (not found in Entra ID*'
        }
    }

    It 'throws on any other failure' {
        InModuleScope Maester {
            Mock Invoke-MtGraphRequest { throw 'Response status code does not indicate success: 403 (Forbidden).' }

            { Get-MtDirectoryObjects -ObjectId 'a' } | Should -Throw '*403*'
        }
    }
}
