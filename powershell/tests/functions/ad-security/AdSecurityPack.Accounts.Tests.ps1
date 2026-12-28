BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'ADSEC.1001 password not required' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:GetChanges = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2'
        $script:GetChangesAll = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
    }

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
    }

    It 'fails and lists an enabled account with the flag, with its flags and an unset password' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=Kiosk,OU=Shared,DC=lab,DC=test'; sAMAccountName = 'kiosk'; userAccountControl = '66080'; pwdLastSet = '0'; whenCreated = $null; objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1300") }
        }
        Test-MtAdsecPasswordNotRequired | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'kiosk' -and $text -match 'PASSWD_NOTREQD' -and $text -match 'Never' }
    }

    It 'searches only enabled users with the flag' {
        Mock Invoke-AdsecLdapSearch { }
        $null = Test-MtAdsecPasswordNotRequired
        Should -Invoke Invoke-AdsecLdapSearch -ParameterFilter { $Filter -match ':=32\)' -and $Filter -match '!\(userAccountControl:1\.2\.840\.113556\.1\.4\.803:=2\)' }
    }

    It 'leaves out trust accounts, which carry the flag by design' {
        Mock Invoke-AdsecLdapSearch { }
        $null = Test-MtAdsecPasswordNotRequired
        Should -Invoke Invoke-AdsecLdapSearch -ParameterFilter { $Filter -match '!\(userAccountControl:1\.2\.840\.113556\.1\.4\.803:=2048\)' }
    }

    It 'passes when no account has the flag' {
        Mock Invoke-AdsecLdapSearch { }
        Test-MtAdsecPasswordNotRequired | Should -BeTrue
    }

    It 'passes when the only account is excluded by SID' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=Kiosk,DC=lab,DC=test'; sAMAccountName = 'kiosk'; userAccountControl = '544'; pwdLastSet = '0'; objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1300") }
        }
        Mock Get-MtSetting { @{ 'ADSEC.1001' = @("$script:DomainSid-1300") } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        Test-MtAdsecPasswordNotRequired | Should -BeTrue
    }

    It 'skips rather than passes when there is no connection' {
        Mock Get-AdsecLdapContext { $null }
        Test-MtAdsecPasswordNotRequired | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
}

Describe 'Accounts and passwords: 1017, 1018, 1019' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516", "$script:DomainSid-1100") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestUserEntry([string] $Name, [string] $Rid, [hashtable] $Extra = @{}) {
            $entry = [ordered]@{
                DistinguishedName  = "CN=$Name,CN=Users,DC=lab,DC=test"
                sAMAccountName     = $Name
                objectSid          = ConvertTo-TestSidBytes -Sid "$script:DomainSid-$Rid"
                objectClass        = @('top', 'person', 'organizationalPerson', 'user')
                userAccountControl = '512'
            }
            foreach ($key in $Extra.Keys) { $entry[$key] = $Extra[$key] }
            [pscustomobject]$entry
        }

        function Get-TestFileTime([double] $DaysAgo) { [datetime]::UtcNow.AddDays(-$DaysAgo).ToFileTimeUtc().ToString() }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecSchemaGuidMap { $null }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '1017 unused gMSAs' {
        BeforeEach {
            $acl = New-TestAcl
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-2001" -Mask 0x10000000
            $script:Readers = ConvertTo-TestSecurityDescriptorBytes -Acl $acl -Owner 'S-1-5-32-544'
        }

        It 'lists a gMSA nobody may use and one not signed in for long, not one in use' {
            Mock Invoke-AdsecLdapSearch {
                (New-TestUserEntry -Name 'gm-used$' -Rid 3001 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 3); whenCreated = '20200101000000.0Z'; 'msDS-GroupMSAMembership' = $script:Readers })
                (New-TestUserEntry -Name 'gm-orphan$' -Rid 3002 -Extra @{ lastLogonTimestamp = $null; whenCreated = '20200101000000.0Z'; 'msDS-GroupMSAMembership' = $null })
                (New-TestUserEntry -Name 'gm-idle$' -Rid 3003 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 200); whenCreated = '20200101000000.0Z'; 'msDS-GroupMSAMembership' = $script:Readers })
            }
            Test-MtAdsecUnusedGmsa | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '2 enabled group managed' -and $Result -match 'gm-orphan\$ \| No principal may retrieve its password; Never signed in' -and
                $Result -match 'gm-idle\$ \| No sign-in for 200 days' -and $Result -notmatch 'gm-used'
            }
        }

        It 'does not call a new gMSA unused for never having signed in' {
            Mock Invoke-AdsecLdapSearch { New-TestUserEntry -Name 'gm-new$' -Rid 3004 -Extra @{ lastLogonTimestamp = $null; whenCreated = [datetime]::UtcNow.AddDays(-2).ToString('yyyyMMddHHmmss.0Z'); 'msDS-GroupMSAMembership' = $script:Readers } }
            Test-MtAdsecUnusedGmsa | Should -BeTrue
        }
    }

    Context '1018 fine-grained policy targets' {
        BeforeEach {
            $script:Targets = @{
                'CN=Password Settings Container,CN=System,DC=lab,DC=test' = [pscustomobject]@{ cn = 'Password Settings Container' }
                'CN=GG,DC=lab,DC=test'    = [pscustomobject]@{ objectClass = @('top', 'group'); groupType = '-2147483646' }
                'CN=DL,DC=lab,DC=test'    = [pscustomobject]@{ objectClass = @('top', 'group'); groupType = '-2147483644' }
                'CN=Dist,DC=lab,DC=test'  = [pscustomobject]@{ objectClass = @('top', 'group'); groupType = '2' }
                'CN=Alice,DC=lab,DC=test' = [pscustomobject]@{ objectClass = @('top', 'person', 'organizationalPerson', 'user') }
                'CN=PC1,DC=lab,DC=test'   = [pscustomobject]@{ objectClass = @('top', 'person', 'organizationalPerson', 'user', 'computer') }
            }
            Mock Get-AdsecObjectByDn { $script:Targets[$DistinguishedName] }
            Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=Admins PSO,CN=Password Settings Container,CN=System,DC=lab,DC=test'; name = 'Admins PSO'; 'msDS-PSOAppliesTo' = @('CN=GG,DC=lab,DC=test', 'CN=DL,DC=lab,DC=test', 'CN=Dist,DC=lab,DC=test', 'CN=Alice,DC=lab,DC=test', 'CN=PC1,DC=lab,DC=test') } }
        }

        It 'lists assignments to domain local and distribution groups and computers, not to users or global groups' {
            Test-MtAdsecPsoTarget | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '3 fine-grained' -and $Result -match 'Domain local group' -and $Result -match 'Distribution group' -and $Result -match 'A computer object' -and
                $Result -notmatch 'CN=GG,' -and $Result -notmatch 'CN=Alice,'
            }
        }

        It 'reports Investigate when the Password Settings Container cannot be read' {
            $script:Targets.Remove('CN=Password Settings Container,CN=System,DC=lab,DC=test')
            Test-MtAdsecPsoTarget | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Domain Admins' }
        }
    }

    Context '1019 gMSA adoption' {
        BeforeEach {
            $script:Gmsa = @()
            $script:Spn = @((New-TestUserEntry -Name 'svc-sql' -Rid 1400 -Extra @{ servicePrincipalName = 'MSSQLSvc/sql01.lab.test:1433'; pwdLastSet = (Get-TestFileTime 900) }))
            $script:RootKeys = @()
            Mock Invoke-AdsecLdapSearch {
                if ($Filter -like '*msDS-GroupManagedServiceAccount*') { return $script:Gmsa }
                if ($Filter -like '*servicePrincipalName=*') { return $script:Spn }
                if ($Filter -eq '(objectClass=msKds-ProvRootKey)') { return $script:RootKeys }
                if ($BaseDN -like 'CN=Master Root Keys,*' -and $Scope -eq 'Base') { return [pscustomobject]@{ DistinguishedName = $BaseDN; cn = 'Master Root Keys' } }
            }
        }

        It 'fails with no gMSA while a user account has an SPN, and notes a missing KDS root key' {
            Test-MtAdsecGmsaAdoption | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'no enabled group managed service account, while 1 enabled user' -and $Result -match 'svc-sql \| MSSQLSvc/sql01' -and $Result -match 'no KDS root key' }
        }

        It 'does not mention the KDS root key when one exists' {
            $script:RootKeys = @([pscustomobject]@{ DistinguishedName = 'CN=key,CN=Master Root Keys'; cn = 'key' })
            Test-MtAdsecGmsaAdoption | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -notmatch 'KDS' }
        }

        It 'passes when gMSAs are in use, noting remaining SPN user accounts' {
            $script:Gmsa = @((New-TestUserEntry 'gm-web$' 3001))
            Test-MtAdsecGmsaAdoption | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'uses group managed service accounts \(1 enabled\)' -and $Result -match '1 enabled user account\(s\) still have service principal names' }
        }

        It 'passes when no user account has an SPN' {
            $script:Spn = @()
            Test-MtAdsecGmsaAdoption | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'no service account needs replacing' }
        }
    }
}

Describe 'Accounts and passwords: 1020, 1021' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-500", "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516", "$script:DomainSid-1100") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestUserEntry([string] $Name, [string] $Rid, [hashtable] $Extra = @{}) {
            $entry = [ordered]@{
                DistinguishedName  = "CN=$Name,CN=Users,DC=lab,DC=test"
                sAMAccountName     = $Name
                objectSid          = ConvertTo-TestSidBytes -Sid "$script:DomainSid-$Rid"
                objectClass        = @('top', 'person', 'organizationalPerson', 'user')
                userAccountControl = '512'
            }
            foreach ($key in $Extra.Keys) { $entry[$key] = $Extra[$key] }
            [pscustomobject]$entry
        }

        function New-TestMember([string] $Name, [string] $Rid, [string] $Class = 'user', [string] $Uac = '512') {
            [pscustomobject]@{
                DistinguishedName  = "CN=$Name,CN=Users,DC=lab,DC=test"
                sAMAccountName     = $Name
                objectClass        = @('top', $Class)
                userAccountControl = $Uac
                Sid                = "$script:DomainSid-$Rid"
            }
        }

        function Get-TestFileTime([double] $DaysAgo) { [datetime]::UtcNow.AddDays(-$DaysAgo).ToFileTimeUtc().ToString() }
        function Get-TestInterval([double] $Minutes) { ([long](-$Minutes * 600000000)).ToString() }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '1020 inactive users' {
        It 'lists users idle by both sign-in and password change, including never signed in, and skips Tier 0 and new or active ones' {
            $old = '20200101000000.0Z'
            Mock Invoke-AdsecLdapSearch {
                (New-TestUserEntry -Name 'idle' -Rid 1301 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 200); pwdLastSet = (Get-TestFileTime 300); whenCreated = $old })
                (New-TestUserEntry -Name 'never' -Rid 1302 -Extra @{ lastLogonTimestamp = $null; pwdLastSet = (Get-TestFileTime 100); whenCreated = $old })
                (New-TestUserEntry -Name 'active' -Rid 1303 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 3); pwdLastSet = (Get-TestFileTime 300); whenCreated = $old })
                (New-TestUserEntry -Name 'newpw' -Rid 1304 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 200); pwdLastSet = (Get-TestFileTime 10); whenCreated = $old })
                (New-TestUserEntry -Name 'fresh' -Rid 1305 -Extra @{ lastLogonTimestamp = $null; pwdLastSet = (Get-TestFileTime 2); whenCreated = [datetime]::UtcNow.AddDays(-2).ToString('yyyyMMddHHmmss.0Z') })
                (New-TestUserEntry -Name 'admin' -Rid 1100 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 400); pwdLastSet = (Get-TestFileTime 400); whenCreated = $old })
            }
            Test-MtAdsecInactiveUser | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '2 enabled user' -and $Result -match '\| idle \|' -and $Result -match '\| never \| Never \|' -and
                $Result -notmatch '\| (active|newpw|fresh|admin) \|' -and $Result -match '40% of the 5 enabled' -and $Result -match 'grade 1'
            }
        }

        It 'lists Tier 0 accounts too, with a note, when the privileged groups cannot be read' {
            Mock Get-AdsecPrivilegedPrincipal { $null }
            Mock Invoke-AdsecLdapSearch { New-TestUserEntry -Name 'admin' -Rid 1100 -Extra @{ lastLogonTimestamp = (Get-TestFileTime 400); pwdLastSet = (Get-TestFileTime 400); whenCreated = '20200101000000.0Z' } }
            Test-MtAdsecInactiveUser | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| admin \|' -and $Result -match 'Tier 0 accounts are listed here too' }
        }
    }

    Context '1021 SID history inventory' {
        It 'lists values 9006 does not report, marking untrusted source domains' {
            $trustedSid = 'S-1-5-21-444444444-555555555-666666666'
            $goneSid = 'S-1-5-21-777777777-888888888-999999999'
            Mock Invoke-AdsecLdapSearch {
                if ($Filter -eq '(objectClass=trustedDomain)') {
                    [pscustomobject]@{ trustPartner = 'old.test'; securityIdentifier = (ConvertTo-TestSidBytes -Sid $trustedSid) }
                    return
                }
                New-TestUserEntry -Name 'migrated' -Rid 1401 -Extra @{ sIDHistory = @((ConvertTo-TestSidBytes -Sid "$trustedSid-1105"), (ConvertTo-TestSidBytes -Sid "$goneSid-2200"), (ConvertTo-TestSidBytes -Sid "$goneSid-512"), (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1500")) }
            }
            Test-MtAdsecSidHistoryPresent | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 SID history' -and $text -match "$trustedSid-1105 \| old\.test \(trusted\)" -and $text -match "$goneSid-2200 \| Not trusted" -and
                $text -notmatch "$goneSid-512" -and $text -notmatch "$script:DomainSid-1500"
            }
        }

        It 'passes when no account has SID history' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecSidHistoryPresent | Should -BeTrue
        }

        It 'is Investigate when the privileged groups cannot be read' {
            Mock Get-AdsecPrivilegedPrincipal { $null }
            Test-MtAdsecSidHistoryPresent | Should -BeNullOrEmpty
        }
    }
}

Describe 'Accounts and passwords: 1022, 1023' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-500", "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516", "$script:DomainSid-1100") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestEntry([string] $Dn, [hashtable] $Values = @{}) {
            $entry = [ordered]@{ DistinguishedName = $Dn }
            foreach ($key in $Values.Keys) { $entry[$key] = $Values[$key] }
            [pscustomobject]$entry
        }

        function Get-TestFileTime([double] $DaysAgo) { [datetime]::UtcNow.AddDays(-$DaysAgo).ToFileTimeUtc().ToString() }

        function Set-TestHeuristic([int] $Position, [string] $Char, [string] $Base = '0000000001000000000200000001130') {
            $chars = $Base.ToCharArray()
            $chars[$Position - 1] = $Char
            -join $chars
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecSchemaGuidMap { $null }
    }

    Context '1022 computer host name mismatch' {
        It 'lists mismatches and allows 15-character account names' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=ws1,DC=lab,DC=test' @{ sAMAccountName = 'WS1$'; dNSHostName = 'ws1.lab.test'; userAccountControl = '4096' }
                New-TestEntry 'CN=longname,DC=lab,DC=test' @{ sAMAccountName = 'VERYLONGHOSTNAM$'; dNSHostName = 'verylonghostname01.lab.test'; userAccountControl = '4096' }
                New-TestEntry 'CN=evil,DC=lab,DC=test' @{ sAMAccountName = 'EVIL$'; dNSHostName = 'dc01.lab.test'; userAccountControl = '4096' }
            }
            Test-MtAdsecComputerHostNameMismatch | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc01.lab.test' -and $Result -notmatch 'ws1.lab.test' -and $Result -notmatch 'verylonghostname' }
        }

        It 'is Investigate when the search fails' {
            Mock Invoke-AdsecLdapSearch { throw 'busy' }
            Test-MtAdsecComputerHostNameMismatch | Should -BeNullOrEmpty
        }
    }

    Context '1023 Tier 0 mail' {
        It 'lists enabled Tier 0 users with mail, not disabled ones or computers' {
            Mock Get-AdsecTier0Account {
                [pscustomobject]@{ DistinguishedName = 'CN=admin,DC=lab,DC=test'; sAMAccountName = 'admin'; objectClass = @('top', 'user'); userAccountControl = '512'; mail = 'admin@lab.test'; Via = 'Domain Admins'; objectSid = $null }
                [pscustomobject]@{ DistinguishedName = 'CN=old,DC=lab,DC=test'; sAMAccountName = 'old'; objectClass = @('top', 'user'); userAccountControl = '514'; mail = 'old@lab.test'; Via = 'Domain Admins'; objectSid = $null }
                [pscustomobject]@{ DistinguishedName = 'CN=clean,DC=lab,DC=test'; sAMAccountName = 'clean'; objectClass = @('top', 'user'); userAccountControl = '512'; mail = $null; Via = 'Domain Admins'; objectSid = $null }
            }
            Test-MtAdsecTier0Mail | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'admin@lab.test' -and $text -notmatch 'old@' }
        }
    }
}

Describe 'Accounts and passwords: 1002, 1012' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-500", "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516", "$script:DomainSid-1100") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestEntry([string] $Dn, [hashtable] $Values = @{}) {
            $entry = [ordered]@{ DistinguishedName = $Dn }
            foreach ($key in $Values.Keys) { $entry[$key] = $Values[$key] }
            [pscustomobject]$entry
        }

        function Get-TestFileTime([double] $DaysAgo) { [datetime]::UtcNow.AddDays(-$DaysAgo).ToFileTimeUtc().ToString() }

        function Set-TestHeuristic([int] $Position, [string] $Char, [string] $Base = '0000000001000000000200000001130') {
            $chars = $Base.ToCharArray()
            $chars[$Position - 1] = $Char
            -join $chars
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    It '1002 searches computers as well as users and shows the type' {
        Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=PC1,DC=lab,DC=test' @{ sAMAccountName = 'PC1$'; objectClass = @('top', 'user', 'computer'); pwdLastSet = (Get-TestFileTime 3) } } -ParameterFilter { $Filter -like '*objectCategory=computer*' }
        Test-MtAdsecReversibleEncryption | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'PC1\$ \| computer' }
    }

    It '1012 also asks for Windows NT 4.0' {
        Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=NT4,DC=lab,DC=test' @{ sAMAccountName = 'NT4$'; operatingSystem = 'Windows NT'; operatingSystemVersion = '4.0' } } -ParameterFilter { $Filter -like '*operatingSystemVersion=4.*' -and $Filter -like '*Windows NT*' }
        Test-MtAdsecUnsupportedOperatingSystem | Should -BeFalse
    }
}

Describe 'Accounts and passwords: 1024' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-500", "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestEntry([string] $Dn, [hashtable] $Values = @{}) {
            $entry = [ordered]@{ DistinguishedName = $Dn }
            foreach ($key in $Values.Keys) { $entry[$key] = $Values[$key] }
            [pscustomobject]$entry
        }

        function New-TestSecretMap {
            $byName = @{}; $byGuid = @{}
            foreach ($name in $script:SecretGuid.Keys) {
                $byName[$name] = $script:SecretGuid[$name]
                $byGuid[$script:SecretGuid[$name].ToString()] = [pscustomobject]@{ Name = $name; Kind = 'Attribute'; PropertySet = $null }
            }
            [pscustomobject]@{ ByName = $byName; ByGuid = $byGuid }
        }

        $script:SecretGuid = @{
            'msFVE-RecoveryPassword' = [guid]'43061ac1-c8ad-4ccc-b785-2bfac20fc60a'
            'msFVE-KeyPackage'       = [guid]'1fd55ea8-88a7-47dc-8129-0daa97186a54'
            'msTPM-OwnerInformation' = [guid]'aa4e1a6d-550d-4e05-8c35-4afcb917a9fe'
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '1024 weak fine-grained password policies' {
        BeforeEach {
            $script:Container = 'CN=Password Settings Container,CN=System,DC=lab,DC=test'
            $script:Objects = @{
                $script:Container = [pscustomobject]@{ cn = 'Password Settings Container' }
                'DC=lab,DC=test'  = [pscustomobject]@{ minPwdLength = '15'; pwdHistoryLength = '24'; pwdProperties = '0'; lockoutThreshold = '5' }
            }
            Mock Get-AdsecObjectByDn { $script:Objects[$DistinguishedName] }
            $script:Policies = @(
                New-TestEntry "CN=Service,$script:Container" @{ name = 'Service'; 'msDS-PasswordSettingsPrecedence' = '20'; 'msDS-MinimumPasswordLength' = '8'; 'msDS-PasswordHistoryLength' = '24'
                    'msDS-PasswordReversibleEncryptionEnabled' = 'FALSE'; 'msDS-LockoutThreshold' = '0'; 'msDS-PSOAppliesTo' = @('CN=svc-app,OU=Service,DC=lab,DC=test') }
                New-TestEntry "CN=Admins,$script:Container" @{ name = 'Admins'; 'msDS-PasswordSettingsPrecedence' = '10'; 'msDS-MinimumPasswordLength' = '20'; 'msDS-PasswordHistoryLength' = '24'
                    'msDS-PasswordReversibleEncryptionEnabled' = 'FALSE'; 'msDS-LockoutThreshold' = '3'; 'msDS-PSOAppliesTo' = @('CN=Tier0,OU=Groups,DC=lab,DC=test') }
                New-TestEntry "CN=Unused,$script:Container" @{ name = 'Unused'; 'msDS-PasswordSettingsPrecedence' = '30'; 'msDS-MinimumPasswordLength' = '1'; 'msDS-PasswordHistoryLength' = '0'
                    'msDS-PasswordReversibleEncryptionEnabled' = 'TRUE'; 'msDS-LockoutThreshold' = '0'; 'msDS-PSOAppliesTo' = $null }
            )
            Mock Invoke-AdsecLdapSearch { $script:Policies }
        }

        It 'lists weaker settings of PSOs in use, not stronger PSOs or ones that apply to no one' {
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 setting\(s\)' -and
                $text -match 'Service \| 20 \| svc-app \| Minimum password length \| 8 characters \| 15 characters \| 15 or more \| Weaker than the domain policy; Weaker than current guidance' -and
                $text -match 'Service .*Account lockout threshold \| Off \(0\) \| 5 failed attempts' -and
                $text -notmatch '\| Admins \|' -and $text -match 'apply to no one and were not checked: Unused'
            }
        }

        It 'flags a PSO below guidance even when the domain policy is just as weak' {
            $script:Objects['DC=lab,DC=test'] = [pscustomobject]@{ minPwdLength = '7'; pwdHistoryLength = '24'; pwdProperties = '0'; lockoutThreshold = '0' }
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Minimum password length \| 8 characters \| 7 characters \| 15 or more \| Weaker than current guidance \|' }
        }

        It 'flags reversible encryption and a shorter history than the domain policy' {
            $script:Policies = @(New-TestEntry "CN=Legacy,$script:Container" @{ name = 'Legacy'; 'msDS-PasswordSettingsPrecedence' = '5'; 'msDS-MinimumPasswordLength' = '15'; 'msDS-PasswordHistoryLength' = '10'
                    'msDS-PasswordReversibleEncryptionEnabled' = 'TRUE'; 'msDS-LockoutThreshold' = '5'; 'msDS-PSOAppliesTo' = @('CN=legacy-app,DC=lab,DC=test') })
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Enforce password history \| 10 passwords' -and $Result -match 'reversible encryption \| Enabled \| Disabled' }
        }

        It 'passes when every PSO in use is at least as strong' {
            $script:Policies = @($script:Policies[1])
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeTrue
        }

        It 'says so plainly when no PSO applies to anyone' {
            $script:Policies = @($script:Policies[2])
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'No fine-grained password policy applies to any user or group' -and $Result -notmatch 'The 0 ' -and $Result -match 'not checked: Unused' }
        }

        It 'is Investigate when the Password Settings Container cannot be read' {
            $script:Objects.Remove($script:Container)
            Test-MtAdsecWeakFineGrainedPolicy | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Domain Admins' }
        }
    }
}
