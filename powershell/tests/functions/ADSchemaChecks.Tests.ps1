Describe 'Active Directory schema checks' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name @('Test-MtAdSchemaModificationYearCount', 'Test-MtAdSchemaVersionEntryCount', 'Test-MtAdLapsInstalledStatus', 'Get-MtLdapSchemaObject', 'Get-MtSelectionTag')
    }

    BeforeEach {
        $script:Details = $null
        $script:SchemaState = [ordered]@{
            SchemaContainer = [pscustomobject]@{ ObjectVersion = 91; DistinguishedName = 'CN=Schema,CN=Configuration,DC=example,DC=com' }
            SchemaObjects = @()
            LapsInstalled = $false
        }
        Mock -ModuleName Maester Get-MtADDomainState { $script:SchemaState }
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result, [switch] $Investigate) $script:Details = @{ Text = $Result; Investigate = $Investigate.IsPresent } }
    }

    It 'reports the year counts, object details and missing creation dates as Investigate' {
        $script:SchemaState.SchemaObjects = @(
            [pscustomobject]@{ Name = 'Person'; WhenCreated = [datetime]'2020-01-01' }
            [pscustomobject]@{ Name = 'Device'; WhenCreated = [datetime]'2020-06-01' }
            [pscustomobject]@{ Name = 'Computer' }
        )
        Test-MtAdSchemaModificationYearCount | Should -BeTrue
        $script:Details.Investigate | Should -BeTrue
        $script:Details.Text | Should -BeLike '*| 2020 | 2 |*| 2020 | Device |*'
        $script:Details.Text | Should -BeLike '*1 schema object(s) without a creation date*'
        Should -Invoke Get-MtADDomainState -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Categories -eq 'Schema' }
    }

    It 'reports version 91 and every visible class definition without counting attributes as classes' {
        $script:SchemaState.SchemaObjects = @(1..12 | ForEach-Object {
            [pscustomobject]@{ Name = ('Class{0:D2}' -f $_); ObjectClass = @('top', 'classSchema') }
        }) + @([pscustomobject]@{ Name = 'NotAClass'; ObjectClass = @('top', 'attributeSchema') })
        Test-MtAdSchemaVersionEntryCount | Should -BeTrue
        $script:Details.Investigate | Should -BeTrue
        $script:Details.Text | Should -BeLike '*| 91 |*Windows Server 2025*| Visible class definitions | 12 |*| Class12 |*'
        $script:Details.Text | Should -Not -BeLike '*NotAClass*'
    }

    It 'reports an unrecognized version as inventory rather than an upgrade requirement' {
        $script:SchemaState.SchemaContainer.ObjectVersion = 999
        Test-MtAdSchemaVersionEntryCount | Should -BeTrue
        $script:Details.Investigate | Should -BeTrue
        $script:Details.Text | Should -BeLike '*| 999 |*Unmapped schema version*'
    }

    It 'does not treat uncollected schema objects as a valid empty inventory' {
        $script:SchemaState.SchemaObjects = $null
        { Test-MtAdSchemaModificationYearCount } | Should -Throw '*schema object inventory*'
        { Test-MtAdSchemaVersionEntryCount } | Should -Throw '*schema object inventory*'
        { Test-MtAdLapsInstalledStatus } | Should -Throw '*schema object inventory*'
    }

    It 'does not infer a schema version from an unavailable container' {
        $script:SchemaState.SchemaContainer = $null
        { Test-MtAdSchemaVersionEntryCount } | Should -Throw '*schema version*'
    }

    It 'keeps requesting the schema subtree and projects LDAP names as metadata only' {
        Mock -ModuleName Maester Invoke-MtLdapSearch {
            [pscustomobject]@{
                Name = 'ms-LAPS-Password'; DistinguishedName = 'CN=ms-LAPS-Password,CN=Schema,DC=example,DC=com'
                ObjectClass = @('top', 'attributeSchema'); lDAPDisplayName = 'msLAPS-Password'
            }
        }
        $schemaDN = 'CN=Schema,DC=example,DC=com'
        $connection = [System.DirectoryServices.Protocols.LdapConnection]::new('example.com')
        try {
            $row = Get-MtLdapSchemaObject -Connection $connection -SchemaNamingContext $schemaDN
        } finally {
            $connection.Dispose()
        }
        $row.Name | Should -Be 'ms-LAPS-Password'
        $row.LdapDisplayName | Should -Be 'msLAPS-Password'
        $row.ObjectClass | Should -Contain 'attributeSchema'
        Should -Invoke Invoke-MtLdapSearch -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Scope -eq 'Subtree' -and $SearchBase -eq 'CN=Schema,DC=example,DC=com' -and
            $Attributes -contains 'lDAPDisplayName' -and $Attributes -notcontains 'msLAPS-Password'
        }
    }

    It 'exposes both retired schema IDs to the engine legacy tag matcher' {
        (Get-MtSelectionTag -Test ([pscustomobject]@{ Id = 'AD-SCH-01'; BuiltIn = $true })).Legacy | Should -Contain 'AD-SCH-02'
        (Get-MtSelectionTag -Test ([pscustomobject]@{ Id = 'AD-SCH-03'; BuiltIn = $true })).Legacy | Should -Contain 'AD-SCH-04'
    }

    It 'assesses Windows LAPS definitions and reports legacy separately: <Label>' -ForEach @(
        @{ Label = 'Windows only'; Windows = @('msLAPS-Password','msLAPS-PasswordExpirationTime'); Legacy = @(); Expected = $true; LegacyPair = $false }
        @{ Label = 'both'; Windows = @('msLAPS-Password','msLAPS-PasswordExpirationTime'); Legacy = @('ms-Mcs-AdmPwd','ms-Mcs-AdmPwdExpirationTime'); Expected = $true; LegacyPair = $true }
        @{ Label = 'legacy only'; Windows = @(); Legacy = @('ms-Mcs-AdmPwd','ms-Mcs-AdmPwdExpirationTime'); Expected = $false; LegacyPair = $true }
        @{ Label = 'partial Windows'; Windows = @('msLAPS-Password'); Legacy = @(); Expected = $false; LegacyPair = $false }
        @{ Label = 'neither'; Windows = @(); Legacy = @(); Expected = $false; LegacyPair = $false }
    ) {
        $script:SchemaState.SchemaObjects = @($Windows + $Legacy | ForEach-Object {
            [pscustomobject]@{ LdapDisplayName = $_; ObjectClass = @('top', 'attributeSchema') }
        })
        Test-MtAdLapsInstalledStatus | Should -Be $Expected
        $script:Details.Text | Should -BeLike "*| Windows LAPS base schema pair present | $Expected |*"
        $script:Details.Text | Should -BeLike "*| Legacy Microsoft LAPS schema pair present | $LegacyPair |*"
    }
}
