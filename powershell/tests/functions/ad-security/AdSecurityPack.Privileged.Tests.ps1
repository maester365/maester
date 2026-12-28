BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Privileged access: 3019' -Skip:(-not $IsWindows) {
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

    Context '3019 Tier 0 password policy' {
        BeforeEach {
            $script:Objects = @{
                'DC=lab,DC=test'                     = [pscustomobject]@{ minPwdLength = '7'; pwdProperties = '1' }
                'CN=admin1,CN=Users,DC=lab,DC=test' = [pscustomobject]@{ 'msDS-ResultantPSO' = $null }
                'CN=admin2,CN=Users,DC=lab,DC=test' = [pscustomobject]@{ 'msDS-ResultantPSO' = 'CN=Strong,CN=Password Settings Container,CN=System,DC=lab,DC=test' }
                'CN=Strong,CN=Password Settings Container,CN=System,DC=lab,DC=test' = [pscustomobject]@{ name = 'Strong'; 'msDS-MinimumPasswordLength' = '16'; 'msDS-PasswordComplexityEnabled' = 'TRUE'; 'msDS-PasswordReversibleEncryptionEnabled' = 'FALSE' }
            }
            Mock Get-AdsecObjectByDn { $script:Objects[$DistinguishedName] }
            Mock Get-AdsecTier0Account {
                foreach ($name in 'admin1', 'admin2') {
                    $entry = New-TestUserEntry $name $(if ($name -eq 'admin1') { 1101 } else { 1102 })
                    $entry | Add-Member -NotePropertyName Sid -NotePropertyValue "$script:DomainSid-$(if ($name -eq 'admin1') { 1101 } else { 1102 })"
                    $entry | Add-Member -NotePropertyName Via -NotePropertyValue 'Domain Admins' -PassThru
                }
            }
        }

        It 'lists an administrator under a weak domain policy, not one under a strong PSO' {
            Test-MtAdsecPrivilegedPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 enabled Tier 0' -and $Result -match 'admin1 \| Domain Admins \| Domain password policy \| Minimum length 7' -and $Result -notmatch 'admin2' }
        }

        It 'flags a 14-character minimum, below the 15 that NIST and ASD, CISA and NSA recommend' {
            $script:Objects['DC=lab,DC=test'] = [pscustomobject]@{ minPwdLength = '14'; pwdProperties = '1' }
            Test-MtAdsecPrivilegedPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'admin1 \| Domain Admins \| Domain password policy \| Minimum length 14' -and $Result -match 'shorter than 15 characters' }
        }

        It 'reports Investigate when a PSO cannot be read and nothing else is found' {
            $script:Objects['DC=lab,DC=test'] = [pscustomobject]@{ minPwdLength = '15'; pwdProperties = '1' }
            $script:Objects.Remove('CN=Strong,CN=Password Settings Container,CN=System,DC=lab,DC=test')
            Test-MtAdsecPrivilegedPasswordPolicy | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'admin2: its fine-grained password policy' }
        }

        It 'reports Investigate when the domain password policy cannot be read' {
            $script:Objects['DC=lab,DC=test'] = [pscustomobject]@{ minPwdLength = $null; pwdProperties = $null }
            Test-MtAdsecPrivilegedPasswordPolicy | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'minPwdLength' }
        }

        It 'flags reversible encryption in a PSO, but not complexity off' {
            $script:Objects['DC=lab,DC=test'] = [pscustomobject]@{ minPwdLength = '15'; pwdProperties = '1' }
            $script:Objects['CN=Strong,CN=Password Settings Container,CN=System,DC=lab,DC=test'] = [pscustomobject]@{ name = 'Strong'; 'msDS-MinimumPasswordLength' = '16'; 'msDS-PasswordComplexityEnabled' = 'FALSE'; 'msDS-PasswordReversibleEncryptionEnabled' = 'TRUE' }
            Test-MtAdsecPrivilegedPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'admin2 \| Domain Admins \| Fine-grained policy Strong \| Reversible encryption \|' -and $Result -notmatch 'Complexity' }
        }
    }
}

Describe 'Privileged access: 3020, 3021' -Skip:(-not $IsWindows) {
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

    Context '3020 Exchange groups' {
        It 'passes when Exchange is not installed' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecExchangeGroupMembers | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'has not been installed' }
        }

        It 'lists user members outside Tier 0, not servers, nested groups or Tier 0 admins' {
            Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=Organization Management,DC=lab,DC=test'; sAMAccountName = 'Organization Management' } }
            Mock Get-AdsecGroupMember {
                New-TestMember 'helpdesk' 1501
                New-TestMember -Name 'EXCH01$' -Rid 1502 -Class 'computer' -Uac '4096'
                New-TestMember -Name 'Exchange Trusted Subsystem' -Rid 1503 -Class 'group' -Uac $null
                New-TestMember 'admin' 1100
            }
            Test-MtAdsecExchangeGroupMembers | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 membership' -and $Result -match 'helpdesk \| Organization Management' -and $Result -notmatch 'EXCH01|Trusted Subsystem \||admin \|' }
        }
    }

    Context '3021 Group Policy Creator Owners and review groups' {
        BeforeEach {
            Mock Get-AdsecObjectByRid { [pscustomobject]@{ DistinguishedName = 'CN=Group Policy Creator Owners,CN=Users,DC=lab,DC=test'; sAMAccountName = 'Group Policy Creator Owners' } }
        }

        It 'lists members outside Tier 0 of GPCO and a review group, and notes a group not found' {
            Mock Get-MtSetting { if ($Name -eq 'ADSEC.ReviewGroups') { @('VMware Admins', 'Missing Group') } else { $Default } }
            Mock Invoke-AdsecLdapSearch { if ($Filter -match 'VMware') { [pscustomobject]@{ DistinguishedName = 'CN=VMware Admins,DC=lab,DC=test'; sAMAccountName = 'VMware Admins' } } }
            Mock Get-AdsecGroupMember {
                if ($GroupDistinguishedName -like 'CN=VMware*') { New-TestMember 'virt1' 1601 } else { New-TestMember 'gpo-author' 1602; New-TestMember 'admin' 1100 }
            }
            Test-MtAdsecReviewGroupMembers | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '2 membership' -and $Result -match 'gpo-author \| Group Policy Creator Owners' -and $Result -match 'virt1 \| VMware Admins' -and
                $Result -notmatch '\| admin \|' -and $Result -match 'were not found: Missing Group'
            }
        }

        It 'passes when GPCO has only Tier 0 members and no review groups are set' {
            Mock Get-AdsecGroupMember { New-TestMember 'admin' 1100 }
            Test-MtAdsecReviewGroupMembers | Should -BeTrue
        }
    }
}

Describe 'Privileged access: 3022, 3023, 3017' -Skip:(-not $IsWindows) {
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

    Context '3022 Pre-Windows 2000 Compatible Access' {
        BeforeEach {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=Pre-Windows 2000 Compatible Access,CN=Builtin,DC=lab,DC=test' @{ sAMAccountName = 'Pre-Windows 2000 Compatible Access' } }
        }

        It 'lists members other than Authenticated Users, Everyone and Anonymous Logon' {
            Mock Get-AdsecGroupMember {
                [pscustomobject]@{ DistinguishedName = 'CN=S-1-5-11,CN=ForeignSecurityPrincipals,DC=lab,DC=test'; Sid = 'S-1-5-11'; objectClass = @('top', 'foreignSecurityPrincipal') }
                [pscustomobject]@{ DistinguishedName = 'CN=S-1-1-0,CN=ForeignSecurityPrincipals,DC=lab,DC=test'; Sid = 'S-1-1-0'; objectClass = @('top', 'foreignSecurityPrincipal') }
                [pscustomobject]@{ DistinguishedName = 'CN=CA01,CN=Computers,DC=lab,DC=test'; Sid = "$script:DomainSid-2001"; sAMAccountName = 'CA01$'; objectClass = @('top', 'computer'); userAccountControl = '4096' }
            }
            Test-MtAdsecPreWindows2000Members | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'CA01' -and $Result -notmatch 'S-1-5-11' -and $Result -notmatch 'S-1-1-0' }
        }

        It 'passes with only Authenticated Users' {
            Mock Get-AdsecGroupMember { [pscustomobject]@{ DistinguishedName = 'CN=S-1-5-11,CN=ForeignSecurityPrincipals,DC=lab,DC=test'; Sid = 'S-1-5-11'; objectClass = @('top', 'foreignSecurityPrincipal') } }
            Test-MtAdsecPreWindows2000Members | Should -BeTrue
        }

        It 'is Investigate when the group cannot be found' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecPreWindows2000Members | Should -BeNullOrEmpty
        }
    }

    Context '3023 RODC domain configuration' {
        BeforeEach {
            Mock Get-AdsecObjectByRid {
                $dn = "CN=rid$Rid,CN=Users,DC=lab,DC=test"
                $members = @(foreach ($r in 516, 521, 520, 512, 517, 502, 519, 518) { "CN=rid$r,CN=Users,DC=lab,DC=test" })
                New-TestEntry $dn @{ sAMAccountName = "rid$Rid"; member = $members }
            }
            Mock Get-AdsecGroupMember { }
            Mock Invoke-AdsecLdapSearch { }
            Mock Get-AdsecDomainController { }
        }

        It 'passes when the defaults are in place' {
            Test-MtAdsecRodcDomainConfiguration | Should -BeTrue
        }

        It 'lists Allowed group members, missing Denied members, orphaned krbtgt accounts and writable RODC SYSVOL' {
            Mock Get-AdsecObjectByRid {
                $dn = "CN=rid$Rid,CN=Users,DC=lab,DC=test"
                New-TestEntry $dn @{ sAMAccountName = "rid$Rid"; member = @('CN=rid516,CN=Users,DC=lab,DC=test') }
            }
            Mock Get-AdsecGroupMember { [pscustomobject]@{ DistinguishedName = 'CN=branchusers,DC=lab,DC=test'; sAMAccountName = 'branchusers'; Sid = "$script:DomainSid-3000" } }
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=krbtgt_1111,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'krbtgt_1111'; 'msDS-KrbTgtLinkBl' = $null }
                New-TestEntry 'CN=krbtgt_2222,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'krbtgt_2222'; 'msDS-KrbTgtLinkBl' = 'CN=RODC1,OU=Domain Controllers,DC=lab,DC=test' }
            } -ParameterFilter { $Filter -like '*krbtgt_*' }
            Mock Invoke-AdsecLdapSearch { New-TestEntry "CN=SYSVOL Subscription,$BaseDN" @{ cn = 'SYSVOL Subscription'; 'msDFSR-ReadOnly' = 'FALSE' } } -ParameterFilter { $Filter -like '*msDFSR-Subscription*' }
            Mock Get-AdsecDomainController { [pscustomobject]@{ DistinguishedName = 'CN=RODC1,OU=Domain Controllers,DC=lab,DC=test'; ShortName = 'rodc1'; IsReadOnly = $true } }
            Test-MtAdsecRodcDomainConfiguration | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match 'branchusers' -and $text -match 'rid512' -and $text -match 'rid518' -and $text -notmatch '\| rid516 \|' -and
                $text -match 'krbtgt_1111' -and $text -notmatch 'krbtgt_2222' -and $text -match 'rodc1'
            }
        }

        It 'does not look for forest root groups in a child domain' {
            Mock Get-AdsecLdapContext { New-TestLdapContext -RootDomainSid 'S-1-5-21-9-9-9' }
            Mock Get-AdsecObjectByRid {
                New-TestEntry "CN=rid$Rid,CN=Users,DC=lab,DC=test" @{ sAMAccountName = "rid$Rid"; member = @(foreach ($r in 516, 521, 520, 512, 517, 502) { "CN=rid$r,CN=Users,DC=lab,DC=test" }) }
            }
            Test-MtAdsecRodcDomainConfiguration | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'forest root domain' }
        }
    }

    Context '3017 RODC password replication policy (ANSSI defaults)' {
        BeforeEach {
            Mock Get-AdsecDomainController { [pscustomobject]@{ DistinguishedName = 'CN=RODC1,OU=Domain Controllers,DC=lab,DC=test'; sAMAccountName = 'RODC1$'; ShortName = 'rodc1'; IsReadOnly = $true } }
            $script:Sids = @{
                'CN=Administrators,CN=Builtin,DC=lab,DC=test' = 'S-1-5-32-544'; 'CN=Server Operators,CN=Builtin,DC=lab,DC=test' = 'S-1-5-32-549'
                'CN=Account Operators,CN=Builtin,DC=lab,DC=test' = 'S-1-5-32-548'; 'CN=Backup Operators,CN=Builtin,DC=lab,DC=test' = 'S-1-5-32-551'
                'CN=Denied RODC Password Replication Group,CN=Users,DC=lab,DC=test' = "$script:DomainSid-572"
                'CN=Allowed RODC Password Replication Group,CN=Users,DC=lab,DC=test' = "$script:DomainSid-571"
                'CN=Print Operators,CN=Builtin,DC=lab,DC=test' = 'S-1-5-32-550'; 'CN=branch,DC=lab,DC=test' = "$script:DomainSid-3000"
            }
        }

        It 'passes with the default lists' {
            Mock Get-AdsecObjectByDn {
                if ($DistinguishedName -like 'CN=RODC1,*') {
                    New-TestEntry $DistinguishedName @{ 'msDS-RevealOnDemandGroup' = @('CN=Allowed RODC Password Replication Group,CN=Users,DC=lab,DC=test', 'CN=branch,DC=lab,DC=test'); 'msDS-NeverRevealGroup' = @($script:Sids.Keys | Where-Object { $_ -match 'Administrators|Server Op|Account Op|Backup Op|Denied' }) }
                } else { New-TestEntry $DistinguishedName @{ objectSid = ConvertTo-TestSidBytes -Sid $script:Sids[$DistinguishedName] } }
            }
            Test-MtAdsecRodcPasswordPolicy | Should -BeTrue
        }

        It 'lists a missing Denied default and a built-in principal on the Allowed list' {
            Mock Get-AdsecObjectByDn {
                if ($DistinguishedName -like 'CN=RODC1,*') {
                    New-TestEntry $DistinguishedName @{ 'msDS-RevealOnDemandGroup' = @('CN=Print Operators,CN=Builtin,DC=lab,DC=test'); 'msDS-NeverRevealGroup' = @($script:Sids.Keys | Where-Object { $_ -match 'Administrators|Server Op|Account Op|Denied' }) }
                } else { New-TestEntry $DistinguishedName @{ objectSid = ConvertTo-TestSidBytes -Sid $script:Sids[$DistinguishedName] } }
            }
            Test-MtAdsecRodcPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'built-in principal Print Operators' -and $text -match 'does not include: Backup Operators\.' }
        }
    }
}

Describe 'Privileged access: 3024, 3025, 3026' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-500", "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516", "$script:DomainSid-1500") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestEntry([string] $Dn, [hashtable] $Values = @{}) {
            $entry = [ordered]@{ DistinguishedName = $Dn }
            foreach ($key in $Values.Keys) { $entry[$key] = $Values[$key] }
            [pscustomobject]$entry
        }

        function New-TestSd([string] $Owner = "$script:DomainSid-512", [object[]] $Aces = @()) {
            $acl = New-TestAcl
            foreach ($ace in $Aces) { Add-TestObjectAce -Acl $acl @ace }
            ConvertTo-TestSecurityDescriptorBytes -Owner $Owner -Acl $acl
        }

        function New-TestUser([string] $Name, [string] $Rid, [hashtable] $Values = @{}, [string] $Uac = '512', [string] $Class = 'user') {
            $entry = New-TestEntry "CN=$Name,OU=Admins,DC=lab,DC=test" (@{ sAMAccountName = $Name; userAccountControl = $Uac; objectClass = @('top', 'person', 'organizationalPerson', $Class); Sid = "$script:DomainSid-$Rid"; Via = 'Domain Admins' } + $Values)
            $entry
        }

        function New-TestDc([string] $Name) {
            [pscustomobject]@{ DistinguishedName = "CN=$Name,OU=Domain Controllers,DC=lab,DC=test"; dNSHostName = "$Name.lab.test"; sAMAccountName = "$Name`$"; IsReadOnly = $false }
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Get-AdsecSchemaGuidMap { $null }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '3024 group nesting loops' {
        It 'lists the groups of a loop, but not a group that only points into it' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=A,OU=Groups,DC=lab,DC=test' @{ sAMAccountName = 'A'; memberOf = @('CN=B,OU=Groups,DC=lab,DC=test') }
                New-TestEntry 'CN=B,OU=Groups,DC=lab,DC=test' @{ sAMAccountName = 'B'; memberOf = @('CN=C,OU=Groups,DC=lab,DC=test', 'CN=Outside,OU=Groups,DC=lab,DC=test') }
                New-TestEntry 'CN=C,OU=Groups,DC=lab,DC=test' @{ sAMAccountName = 'C'; memberOf = @('CN=A,OU=Groups,DC=lab,DC=test') }
                New-TestEntry 'CN=D,OU=Groups,DC=lab,DC=test' @{ sAMAccountName = 'D'; memberOf = @('CN=A,OU=Groups,DC=lab,DC=test') }
            }
            Test-MtAdsecGroupNestingLoop | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 loop' -and $Result -match '\| A, B, C \| 3 \|' -and $Result -notmatch '\bD\b \|' }
        }

        It 'finds two separate loops and a group that is a member of itself' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=A,DC=lab,DC=test' @{ sAMAccountName = 'A'; memberOf = @('CN=B,DC=lab,DC=test') }
                New-TestEntry 'CN=B,DC=lab,DC=test' @{ sAMAccountName = 'B'; memberOf = @('CN=A,DC=lab,DC=test') }
                New-TestEntry 'CN=E,DC=lab,DC=test' @{ sAMAccountName = 'E'; memberOf = @('CN=E,DC=lab,DC=test') }
                New-TestEntry 'CN=F,DC=lab,DC=test' @{ sAMAccountName = 'F'; memberOf = @('CN=G,DC=lab,DC=test') }
            }
            Test-MtAdsecGroupNestingLoop | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 loop' -and $Result -match '\| A, B \| 2 \|' -and $Result -match '\| E \| 1 \|' }
        }

        It 'passes when nesting has no loop' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=A,DC=lab,DC=test' @{ sAMAccountName = 'A'; memberOf = @('CN=B,DC=lab,DC=test') } }
            Test-MtAdsecGroupNestingLoop | Should -BeTrue
        }

        It 'is Investigate when the groups cannot be read' {
            Mock Invoke-AdsecLdapSearch { throw 'The server is not operational.' }
            Test-MtAdsecGroupNestingLoop | Should -BeNullOrEmpty
        }
    }

    Context '3025 Tier 0 accounts with an SPN' {
        BeforeEach {
            Mock Get-AdsecTier0Account {
                New-TestUser -Name 'svc-sql' -Rid '1101' -Values @{ servicePrincipalName = @('MSSQLSvc/sql01.lab.test:1433'); pwdLastSet = '0' }
                New-TestUser -Name 'krbtgt' -Rid '502' -Values @{ servicePrincipalName = @('kadmin/changepw') } -Uac '514'
                New-TestUser -Name 'old-svc' -Rid '1102' -Values @{ servicePrincipalName = @('HTTP/old') } -Uac '514'
                New-TestUser 'admin' '1103'
                New-TestUser -Name 'DC01$' -Rid '1000' -Values @{ servicePrincipalName = @('ldap/dc01') } -Uac '532480' -Class 'computer'
            }
        }

        It 'lists enabled Tier 0 users with an SPN, not krbtgt, disabled accounts or computers' {
            Test-MtAdsecTier0ServicePrincipalName | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 enabled Tier 0' -and $text -match 'svc-sql.*MSSQLSvc/sql01\.lab\.test:1433.*Not set \(RC4' -and $text -notmatch 'krbtgt|old-svc|DC01' }
        }

        It 'passes when no Tier 0 user has an SPN' {
            Mock Get-AdsecTier0Account { New-TestUser 'admin' '1103' }
            Test-MtAdsecTier0ServicePrincipalName | Should -BeTrue
        }
    }

    Context '3026 Tier 0 accounts without smart card required' {
        BeforeEach {
            Mock Get-AdsecTier0Account {
                New-TestUser 'Administrator' '500'
                New-TestUser 'krbtgt' '502' -Uac '514'
                New-TestUser -Name 'admin-pw' -Rid '1101' -Values @{ pwdLastSet = '0' }
                New-TestUser 'admin-sc' '1102' -Uac '262656'
                New-TestUser 'old-admin' '1103' -Uac '514'
                New-TestUser 'DC01$' '1000' -Uac '532480' -Class 'computer'
            }
        }

        It 'lists enabled Tier 0 users without SMARTCARD_REQUIRED, not the built-in Administrator, krbtgt, disabled accounts or computers' {
            Test-MtAdsecTier0SmartCardRequired | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 enabled Tier 0' -and $Result -match 'admin-pw' -and $Result -notmatch 'Administrator \||krbtgt|admin-sc|old-admin|DC01' }
        }

        It 'passes when only the built-in Administrator signs in with a password' {
            Mock Get-AdsecTier0Account {
                New-TestUser 'Administrator' '500'
                New-TestUser 'admin-sc' '1102' -Uac '262656'
            }
            Test-MtAdsecTier0SmartCardRequired | Should -BeTrue
        }
    }
}
