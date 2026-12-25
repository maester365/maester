Describe 'Active Directory schema checks' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name @('Test-MtAdSchemaModificationYearCount', 'Test-MtAdSchemaVersionEntryCount', 'Test-MtAdLapsInstalledStatus', 'Get-MtAdSchemaInventory', 'Get-MtSelectionTag')
    }

    BeforeEach {
        $script:Details = $null
        $script:SchemaState = [ordered]@{
            SchemaContainer = [pscustomobject]@{ ObjectVersion = 91; WhenCreated = [datetime]'2019-01-01'; DistinguishedName = 'CN=Schema,CN=Configuration,DC=example,DC=com' }
            SchemaObjects = @()
        }
        Mock -ModuleName Maester Invoke-MtADQuery {
            $entries = $null
            if ($null -ne $script:SchemaState.SchemaObjects) {
                $entries = @(foreach ($item in (@($script:SchemaState.SchemaContainer) + $script:SchemaState.SchemaObjects)) {
                    if ($null -eq $item) { continue }
                    $attributes = [ordered]@{}
                    foreach ($property in $item.PSObject.Properties) {
                        if ($property.Name -ne 'DistinguishedName') { $attributes[$property.Name.ToLowerInvariant()] = @($property.Value) }
                    }
                    [pscustomobject]@{ DistinguishedName = $item.DistinguishedName; Attributes = $attributes }
                })
            }
            [pscustomobject]@{ Entries = $entries; Request = @{ SearchBase = 'CN=Schema,CN=Configuration,DC=example,DC=com' } }
        }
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
        Should -Invoke Invoke-MtADQuery -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $NamingContext -eq 'Schema' }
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
        $script:SchemaState.SchemaObjects = @([pscustomobject]@{ Name = 'Person'; ObjectClass = @('top', 'classSchema') })
        { Test-MtAdSchemaVersionEntryCount } | Should -Throw '*schema version*'
        { Test-MtAdLapsInstalledStatus } | Should -Throw '*schema container*'
    }

    It 'uses a schema subtree query and projects only metadata from attribute arrays' {
        $script:SchemaState.SchemaObjects = @([pscustomobject]@{
            Name = 'ms-LAPS-Password'; DistinguishedName = 'CN=ms-LAPS-Password,CN=Schema,CN=Configuration,DC=example,DC=com'
            ObjectClass = @('top', 'attributeSchema'); LdapDisplayName = 'msLAPS-Password'
        })
        $inventory = Get-MtAdSchemaInventory
        $inventory.SchemaContainer.ObjectVersion | Should -Be 91
        $inventory.SchemaObjects.Count | Should -Be 2
        $inventory.SchemaObjects[1].Name | Should -Be 'ms-LAPS-Password'
        $inventory.SchemaObjects[1].LdapDisplayName | Should -Be 'msLAPS-Password'
        $inventory.SchemaObjects[1].ObjectClass | Should -Contain 'attributeSchema'
        $inventory.SchemaObjects[1].WhenCreated | Should -BeNullOrEmpty
        Should -Invoke Invoke-MtADQuery -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Scope -eq 'Subtree' -and $NamingContext -eq 'Schema' -and $AsResult -and
            ($Attributes -join ',') -eq 'name,objectClass,whenCreated,objectVersion,lDAPDisplayName,whenChanged,objectGUID'
        }
    }

    It 'distinguishes a successful empty query from unavailable schema inventory' {
        Mock -ModuleName Maester Invoke-MtADQuery { [pscustomobject]@{ Entries = @(); Request = @{ SearchBase = 'CN=Schema,CN=Configuration,DC=example,DC=com' } } }
        Test-MtAdSchemaModificationYearCount | Should -BeTrue
        $script:Details.Investigate | Should -BeTrue
        $script:Details.Text | Should -BeLike 'Visible schema objects: 0.*'
        { Test-MtAdLapsInstalledStatus } | Should -Throw '*schema container*'
    }

    It 'propagates query errors instead of returning an inventory or LAPS verdict' {
        Mock -ModuleName Maester Invoke-MtADQuery { throw 'Schema query failed.' }
        { Test-MtAdSchemaModificationYearCount } | Should -Throw '*Schema query failed*'
        { Test-MtAdSchemaVersionEntryCount } | Should -Throw '*Schema query failed*'
        { Test-MtAdLapsInstalledStatus } | Should -Throw '*Schema query failed*'
        $script:Details | Should -BeNullOrEmpty
    }

    It 'exposes both retired schema IDs to the engine legacy tag matcher' {
        (Get-MtSelectionTag -Test ([pscustomobject]@{ Id = 'AD-SCH-01'; BuiltIn = $true })).Legacy | Should -Contain 'AD-SCH-02'
        (Get-MtSelectionTag -Test ([pscustomobject]@{ Id = 'AD-SCH-03'; BuiltIn = $true })).Legacy | Should -Contain 'AD-SCH-04'
    }

    It 'assesses Windows LAPS definitions and reports legacy separately: <Label>' -ForEach @(
        @{ Label = 'Windows only'; Windows = @('msLAPS-Password','msLAPS-PasswordExpirationTime'); Legacy = @(); Expected = $true; WindowsStatus = 'Base schema ready'; LegacyStatus = 'Schema not detected' }
        @{ Label = 'both'; Windows = @('msLAPS-Password','msLAPS-PasswordExpirationTime'); Legacy = @('ms-Mcs-AdmPwd','ms-Mcs-AdmPwdExpirationTime'); Expected = $true; WindowsStatus = 'Base schema ready'; LegacyStatus = 'Base schema ready' }
        @{ Label = 'legacy only'; Windows = @(); Legacy = @('ms-Mcs-AdmPwd','ms-Mcs-AdmPwdExpirationTime'); Expected = $false; WindowsStatus = 'Schema not detected'; LegacyStatus = 'Base schema ready' }
        @{ Label = 'partial Windows'; Windows = @('msLAPS-Password'); Legacy = @(); Expected = $false; WindowsStatus = 'Incomplete base schema'; LegacyStatus = 'Schema not detected' }
        @{ Label = 'partial legacy'; Windows = @(); Legacy = @('ms-Mcs-AdmPwdExpirationTime'); Expected = $false; WindowsStatus = 'Schema not detected'; LegacyStatus = 'Incomplete base schema' }
        @{ Label = 'neither'; Windows = @(); Legacy = @(); Expected = $false; WindowsStatus = 'Schema not detected'; LegacyStatus = 'Schema not detected' }
    ) {
        $script:SchemaState.SchemaObjects = @($Windows + $Legacy | ForEach-Object {
            [pscustomobject]@{ LdapDisplayName = $_; ObjectClass = @('top', 'attributeSchema') }
        })
        Test-MtAdLapsInstalledStatus | Should -Be $Expected
        $script:Details.Text | Should -BeLike "*| Windows LAPS | $WindowsStatus |*| Legacy Microsoft LAPS | $LegacyStatus |*Schema evidence*"
        $script:Details.Text | Should -BeLike '*Deployment and password rotation were not assessed*'
    }
}

Describe 'Retired AD schema ID selection' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        $script:SchemaPath = (Resolve-Path "$PSScriptRoot/../../../tests/ad/schema").Path
    }

    It 'resolves CLI includes and merged config/CLI exclusions before selection, preserving wildcards' {
        $selection = InModuleScope Maester {
            $config = Resolve-MtRunConfig -Config @{ Selection = @{ TestId = @('AD-SCH-05'); ExcludeTestId = @('ad-sch-04', 'AD-DC-*') } }
            Resolve-MtSelection -RunConfig $config -TestId @('ad-sch-02', 'AD-SCH-*') -ExcludeTestId @('AD-SCH-03', 'AD-SCH-02')
        }
        ($selection.TestId -join ',') | Should -BeExactly 'AD-SCH-01,AD-SCH-*'
        ($selection.ExcludeTestId -join ',') | Should -BeExactly 'AD-SCH-03,AD-DC-*,AD-SCH-01'
    }

    It 'selects the survivor of a config-only retired ID without keeping the retired ID for unknown-ID checks' {
        $selection = InModuleScope Maester {
            $config = Resolve-MtRunConfig -Config @{ Selection = @{ TestId = @('AD-SCH-04') } }
            Resolve-MtSelection -RunConfig $config
        }
        ($selection.TestId -join ',') | Should -BeExactly 'AD-SCH-03'
    }

    It 'does not reinterpret retired IDs from other AD areas' {
        $selection = InModuleScope Maester {
            $config = Resolve-MtRunConfig -Config @{}
            Resolve-MtSelection -RunConfig $config -TestId 'AD-COMP-02' -ExcludeTestId 'AD-GPOS-06'
        }
        ($selection.TestId -join ',') | Should -BeExactly 'AD-COMP-02'
        ($selection.ExcludeTestId -join ',') | Should -BeExactly 'AD-GPOS-06'
    }

    It 'honors retired IDs in a directly supplied native plan and gives exclusion precedence' {
        $plan = InModuleScope Maester -Parameters @{ SchemaPath = $script:SchemaPath } {
            $config = Resolve-MtRunConfig -Config @{}
            $selection = Resolve-MtSelection -RunConfig $config
            $selection.TestId = @('AD-SCH-02', 'AD-SCH-04')
            $selection.ExcludeTestId = @('AD-SCH-04')
            $tests = @(Get-MtNativeTestInventory -Path $SchemaPath -Root (Split-Path -Parent $SchemaPath) -BuiltIn)
            $context = [pscustomobject]@{ Services = [pscustomobject]@{ ActiveDirectory = $true } }
            Resolve-MtNativePlan -Test $tests -Selection $selection -RunConfig $config -TenantContext $context
        }
        $included = $plan | Where-Object { $_.Test.Id -eq 'AD-SCH-01' }
        $included.Test.BuiltIn | Should -BeTrue
        $included.Disposition | Should -Be 'Run'
        $included.ExactlyNamed | Should -BeTrue
        ($plan | Where-Object { $_.Test.Id -eq 'AD-SCH-03' }).ReasonCode | Should -Be 'ExcludedById'
        ($plan | Where-Object { $_.Test.Id -eq 'AD-SCH-05' }).ReasonCode | Should -Be 'NotSelected'
    }
}
