BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Change detection: 9001, 9002, 9004, 9005, 9006, 9008, 9010, 9011' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"
        $script:Now = [datetime]::UtcNow

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-18', "$script:DomainSid-516", "$script:DomainSid-500") { [void]$set.Add($sid) }
            [pscustomobject]@{
                Groups      = @(
                    [pscustomobject]@{ Name = 'Domain Admins'; Sid = $script:Da; DistinguishedName = 'CN=Domain Admins,CN=Users,DC=lab,DC=test' }
                    [pscustomobject]@{ Name = 'Administrator'; Sid = "$script:DomainSid-500"; DistinguishedName = 'CN=Administrator,CN=Users,DC=lab,DC=test' }
                )
                Members     = @(); SidSet = $set; NotExpanded = @()
            }
        }

        function New-TestValue([string] $Member, [Nullable[datetime]] $Created, [Nullable[datetime]] $Removed) {
            [pscustomobject]@{ ValueDn = "CN=$Member,CN=Users,DC=lab,DC=test"; Created = $Created; Removed = $Removed; Changed = if ($Removed) { $Removed } else { $Created }; Version = 1; OriginatingDc = 'DC01' }
        }

        function ConvertTo-TestSidBytes([string] $Sid) {
            $value = [System.Security.Principal.SecurityIdentifier]$Sid
            $bytes = [byte[]]::new($value.BinaryLength)
            $value.GetBinaryForm($bytes, 0)
            , $bytes
        }

        function Format-TestTime([datetime] $Date) { $Date.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }
    }

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Invoke-AdsecLdapSearch { }
        Mock Get-AdsecObjectByDn { }
    }

    It '9001 lists recent additions and removals but not old ones, and skips the built-in Administrator' {
        Mock Get-AdsecValueMetadata -ParameterFilter { $DistinguishedName -like 'CN=Domain Admins,*' } {
            [pscustomobject]@{ Values = @(
                    New-TestValue -Member 'newadmin' -Created $script:Now.AddDays(-2)
                    New-TestValue -Member 'gone' -Created $script:Now.AddDays(-400) -Removed $script:Now.AddDays(-1)
                    New-TestValue -Member 'oldadmin' -Created $script:Now.AddDays(-400)
                ) }
        }
        Test-MtAdsecPrivilegedGroupChange | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| Domain Admins \| newadmin \| Added \|' -and $Result -match '\| gone \| Removed \|' -and $Result -notmatch 'oldadmin' }
        Should -Invoke Get-AdsecValueMetadata -Times 1 -Exactly
    }

    It '9001 investigates when no group history can be read' {
        Mock Get-AdsecValueMetadata { $null }
        Test-MtAdsecPrivilegedGroupChange | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '9002 lists a member removed within 48 hours of being added' {
        Mock Get-AdsecValueMetadata {
            [pscustomobject]@{ Values = @(
                    New-TestValue -Member 'brief' -Created $script:Now.AddDays(-3).AddMinutes(-30) -Removed $script:Now.AddDays(-3)
                    New-TestValue -Member 'longer' -Created $script:Now.AddDays(-20) -Removed $script:Now.AddDays(-3)
                ) }
        }
        Test-MtAdsecEphemeralPrivilegedMember | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| brief \|' -and $Result -match '30 minutes' -and $Result -notmatch 'longer' }
    }

    It '9001 reports deleted members accurately and lets them be excluded by SID' {
        $recent = 'CN=temp\0ADEL:aaaaaaaa-0000-0000-0000-000000000001,CN=Deleted Objects,DC=lab,DC=test'
        $longAgo = 'CN=veteran\0ADEL:aaaaaaaa-0000-0000-0000-000000000002,CN=Deleted Objects,DC=lab,DC=test'
        $unreadable = 'CN=ghost\0ADEL:aaaaaaaa-0000-0000-0000-000000000003,CN=Deleted Objects,DC=lab,DC=test'
        Mock Get-AdsecValueMetadata -ParameterFilter { $DistinguishedName -like 'CN=Domain Admins,*' } {
            [pscustomobject]@{ Values = @(
                    [pscustomobject]@{ ValueDn = $recent; Created = $script:Now.AddDays(-2); Removed = $null; Changed = $script:Now.AddDays(-2); Version = 1; OriginatingDc = 'DC01' }
                    [pscustomobject]@{ ValueDn = $longAgo; Created = $script:Now.AddDays(-400); Removed = $null; Changed = $script:Now.AddDays(-400); Version = 1; OriginatingDc = 'DC01' }
                    [pscustomobject]@{ ValueDn = $unreadable; Created = $script:Now.AddDays(-400); Removed = $null; Changed = $script:Now.AddDays(-3); Version = 2; OriginatingDc = 'DC01' }
                ) }
        }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $recent } { [pscustomobject]@{ Name = 'temp'; Sid = "$script:DomainSid-4001"; DeletedAt = $script:Now.AddDays(-1); LastKnownParent = '' } }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $longAgo } { [pscustomobject]@{ Name = 'veteran'; Sid = "$script:DomainSid-4002"; DeletedAt = $script:Now.AddDays(-5); LastKnownParent = '' } }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $unreadable } { $null }
        Test-MtAdsecPrivilegedGroupChange | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $text = ConvertFrom-TestMarkdown $Result
            $text -match '\| temp \(deleted [^)]+\) \| Added, account since deleted \|' -and
            $text -match '\| veteran \(deleted [^)]+\) \| Account deleted while a member \|' -and
            $text -match '\| ghost \(deleted\) \| Changed, account since deleted \|' -and
            $text -match '1 change\(s\) concern deleted accounts that could not be read'
        }
        Mock Get-MtSetting -ParameterFilter { $Name -eq 'ADSEC.Exclusions' } { @{ 'ADSEC.9001' = @("$script:DomainSid-4001") } }
        Test-MtAdsecPrivilegedGroupChange | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'veteran' -and $Result -notmatch '\| temp ' }
    }

    It '9002 catches an account deleted soon after being made privileged, and counts deleted members it cannot time' {
        $quick = 'CN=intruder\0ADEL:bbbbbbbb-0000-0000-0000-000000000001,CN=Deleted Objects,DC=lab,DC=test'
        $unknown = 'CN=ghost\0ADEL:bbbbbbbb-0000-0000-0000-000000000002,CN=Deleted Objects,DC=lab,DC=test'
        Mock Get-AdsecValueMetadata {
            [pscustomobject]@{ Values = @(
                    [pscustomobject]@{ ValueDn = $quick; Created = $script:Now.AddDays(-4); Removed = $null; Changed = $script:Now.AddDays(-4); Version = 1; OriginatingDc = 'DC01' }
                    [pscustomobject]@{ ValueDn = $unknown; Created = $script:Now.AddDays(-4); Removed = $null; Changed = $script:Now.AddDays(-4); Version = 1; OriginatingDc = 'DC01' }
                ) }
        }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $quick } { [pscustomobject]@{ Name = 'intruder'; Sid = "$script:DomainSid-4100"; DeletedAt = $script:Now.AddDays(-4).AddHours(3); LastKnownParent = '' } }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $unknown } { $null }
        Test-MtAdsecEphemeralPrivilegedMember | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '\| intruder \(deleted [^)]+\) \|' -and $text -match '\| Account deleted \| 3\.0 hours \|' -and $text -match '1 member\(s\) added in the window have since been deleted' }
    }

    It '9002 tells a removal caused by deleting the account (no Recycle Bin) from an earlier removal' {
        $byDeletion = 'CN=quick\0ADEL:cccccccc-0000-0000-0000-000000000001,CN=Deleted Objects,DC=lab,DC=test'
        $removedFirst = 'CN=tidy\0ADEL:cccccccc-0000-0000-0000-000000000002,CN=Deleted Objects,DC=lab,DC=test'
        $unknown = 'CN=ghost\0ADEL:cccccccc-0000-0000-0000-000000000003,CN=Deleted Objects,DC=lab,DC=test'
        $added = $script:Now.AddDays(-2)
        Mock Get-AdsecValueMetadata {
            [pscustomobject]@{ Values = @(
                    [pscustomobject]@{ ValueDn = $byDeletion; Created = $added; Removed = $added.AddMinutes(20); Changed = $added.AddMinutes(20); Version = 2; OriginatingDc = 'DC01' }
                    [pscustomobject]@{ ValueDn = $removedFirst; Created = $added; Removed = $added.AddSeconds(5); Changed = $added.AddSeconds(5); Version = 2; OriginatingDc = 'DC01' }
                    [pscustomobject]@{ ValueDn = $unknown; Created = $added; Removed = $added.AddMinutes(90); Changed = $added.AddMinutes(90); Version = 2; OriginatingDc = 'DC01' }
                ) }
        }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $byDeletion } { [pscustomobject]@{ Name = 'quick'; Sid = $null; DeletedAt = $added.AddMinutes(20).AddSeconds(3); LastKnownParent = '' } }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $removedFirst } { [pscustomobject]@{ Name = 'tidy'; Sid = $null; DeletedAt = $added.AddHours(6); LastKnownParent = '' } }
        Mock Get-AdsecDeletedObject -ParameterFilter { $DistinguishedName -eq $unknown } { $null }
        Test-MtAdsecEphemeralPrivilegedMember | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $text = ConvertFrom-TestMarkdown $Result
            $text -match '\| quick \(deleted [^)]+\) \|[^\n]*\| Account deleted \| 20 minutes \|' -and
            $text -match '\| tidy \(deleted [^)]+\) \|[^\n]*\| Removed from group \| under a minute \|' -and
            $text -match '\| ghost \(deleted\) \|[^\n]*\| Removed, or account deleted \| 1\.5 hours \|'
        }
    }

    It '9004 fails when AdminSDHolder permissions changed recently and passes otherwise' {
        Mock Get-AdsecAttributeMetadata { @{ ntsecuritydescriptor = [pscustomobject]@{ Attribute = 'nTSecurityDescriptor'; Version = 7; Changed = $script:Now.AddDays(-1); OriginatingDc = 'DC01' } } }
        Test-MtAdsecAdminSdHolderChange | Should -BeFalse
        Mock Get-AdsecAttributeMetadata { @{ ntsecuritydescriptor = [pscustomobject]@{ Attribute = 'nTSecurityDescriptor'; Version = 3; Changed = $script:Now.AddDays(-200); OriginatingDc = 'DC01' } } }
        Test-MtAdsecAdminSdHolderChange | Should -BeTrue
    }

    It '9005 ignores newly created classes and reports changed default permissions' {
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*classSchema*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=User,CN=Schema,CN=Configuration,DC=lab,DC=test'; lDAPDisplayName = 'user' }
            [pscustomobject]@{ DistinguishedName = 'CN=New-Class,CN=Schema,CN=Configuration,DC=lab,DC=test'; lDAPDisplayName = 'newClass' }
        }
        Mock Get-AdsecAttributeMetadata { @{ defaultsecuritydescriptor = [pscustomobject]@{ Version = 2; Changed = $script:Now.AddDays(-1); OriginatingDc = 'DC01' } } } -ParameterFilter { $DistinguishedName -like 'CN=User,*' }
        Mock Get-AdsecAttributeMetadata { @{ defaultsecuritydescriptor = [pscustomobject]@{ Version = 1; Changed = $script:Now.AddDays(-1); OriginatingDc = 'DC01' } } } -ParameterFilter { $DistinguishedName -like 'CN=New-Class,*' }
        Test-MtAdsecDefaultSecurityDescriptorChange | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| user \|' -and $Result -notmatch 'newClass' }
    }

    It '9006 flags Domain Admins and same-domain SIDs in SID history but not a migrated foreign user SID' {
        $foreign = 'S-1-5-21-9999999999-8888888888-7777777777-1234'
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(sIDHistory=*)' } {
            [pscustomobject]@{ DistinguishedName = 'CN=mallory,DC=lab,DC=test'; sAMAccountName = 'mallory'; objectClass = @('top', 'user'); userAccountControl = '512'; objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-3000")
                sIDHistory = @((ConvertTo-TestSidBytes 'S-1-5-21-9999999999-8888888888-7777777777-512'), (ConvertTo-TestSidBytes "$script:DomainSid-1105"))
            }
            [pscustomobject]@{ DistinguishedName = 'CN=migrated,DC=lab,DC=test'; sAMAccountName = 'migrated'; objectClass = @('top', 'user'); userAccountControl = '512'; objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-3001"); sIDHistory = (ConvertTo-TestSidBytes $foreign) }
        }
        Test-MtAdsecPrivilegedSidHistory | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Privileged RID 512' -and $Result -match 'SID of this domain' -and $Result -notmatch 'migrated' }
    }

    It '9008 flags an NTDS Settings object on a member server and a GC service name on a workstation' {
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=nTDSDSA)' } {
            [pscustomobject]@{ DistinguishedName = 'CN=NTDS Settings,CN=DC01,CN=Servers,CN=Site,CN=Sites,CN=Configuration,DC=lab,DC=test' }
            [pscustomobject]@{ DistinguishedName = 'CN=NTDS Settings,CN=ROGUE,CN=Servers,CN=Site,CN=Sites,CN=Configuration,DC=lab,DC=test' }
        }
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*GC/*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=WS1,CN=Computers,DC=lab,DC=test'; sAMAccountName = 'WS1$'; userAccountControl = '4096' }
            [pscustomobject]@{ DistinguishedName = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test'; sAMAccountName = 'DC01$'; userAccountControl = '532480' }
        }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN=DC01,CN=Servers,*' } { [pscustomobject]@{ cn = 'DC01'; serverReference = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test' } }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN=ROGUE,CN=Servers,*' } { [pscustomobject]@{ cn = 'ROGUE'; serverReference = 'CN=ROGUE,CN=Computers,DC=lab,DC=test' } }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test' } { [pscustomobject]@{ userAccountControl = '532480' } }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq 'CN=ROGUE,CN=Computers,DC=lab,DC=test' } { [pscustomobject]@{ userAccountControl = '4096' } }
        Test-MtAdsecRogueDomainController | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| ROGUE \| NTDS Settings object linked to a computer that is not a domain controller' -and $Result -match '\| WS1\$ \|' -and $Result -notmatch '\| DC01' }
    }

    It '9001 investigates when no privileged group is found' {
        Mock Get-AdsecPrivilegedPrincipal { $model = New-TestModel; $model.Groups = @(); $model }
        Test-MtAdsecPrivilegedGroupChange | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '9010 flags a context menu entry that runs a program but not a CLSID entry or the built-in Remote Storage entry' {
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=DisplaySpecifiers,*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=user-Display,CN=409,CN=DisplaySpecifiers,CN=Configuration,DC=lab,DC=test'; cn = 'user-Display'
                adminContextMenu = @('0,{08eb4fa6-6ffd-11d1-b0e0-00c04fd8dca6}', '5,Reset helper,\\evil\share\tool.exe'); shellContextMenu = $null
            }
            [pscustomobject]@{ DistinguishedName = 'CN=remoteStorageServicePoint-Display,CN=407,CN=DisplaySpecifiers,CN=Configuration,DC=lab,DC=test'; cn = 'remoteStorageServicePoint-Display'
                adminContextMenu = '0,&Verwalten...,RsAdmin.msc'; shellContextMenu = $null
            }
        }
        Test-MtAdsecDisplaySpecifierProgram | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'user-Display \(409\)' -and $text -match 'tool\.exe' -and $text -notmatch '08eb4fa6' -and $text -notmatch 'RsAdmin' }
    }

    It '9011 and 9012 find a zero-width look-alike of Domain Admins' {
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*objectCategory=group*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=Domain Admins,CN=Users,DC=lab,DC=test'; name = 'Domain Admins'; sAMAccountName = 'Domain Admins'; displayName = $null; userPrincipalName = $null; objectClass = @('top', 'group') }
            [pscustomobject]@{ DistinguishedName = "CN=Domain Admins$([char]0x200B),OU=Staff,DC=lab,DC=test"; name = "Domain Admins$([char]0x200B)"; sAMAccountName = "Domain Admins$([char]0x200B)"; displayName = $null; userPrincipalName = $null; objectClass = @('top', 'group') }
            [pscustomobject]@{ DistinguishedName = 'CN=alice,CN=Users,DC=lab,DC=test'; name = 'alice'; sAMAccountName = 'alice'; displayName = 'Alice'; userPrincipalName = 'alice@lab.test'; objectClass = @('top', 'user') }
        }
        Test-MtAdsecHiddenCharacterName | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'Domain Admins\[U\+200B\]' -and $text -match 'U\+200B' -and $text -notmatch 'alice' }
        Test-MtAdsecLookAlikeName | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 account\(s\)' -and $Result -notmatch 'alice' }
    }
}

Describe 'Change detection: 9013, 9014' -Skip:(-not $IsWindows) {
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

    It '9013 lists objects created in the window, newest first, naming GPOs by display name' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=newuser,CN=Users,DC=lab,DC=test'; sAMAccountName = 'newuser'; objectClass = @('top', 'person', 'organizationalPerson', 'user'); whenCreated = [datetime]::UtcNow.AddDays(-5).ToString('yyyyMMddHHmmss.0Z') }
            [pscustomobject]@{ DistinguishedName = 'CN={11111111-2222-3333-4444-555555555555},CN=Policies,CN=System,DC=lab,DC=test'; name = '{11111111-2222-3333-4444-555555555555}'; displayName = 'New GPO'; objectClass = @('top', 'container', 'groupPolicyContainer'); whenCreated = [datetime]::UtcNow.AddDays(-1).ToString('yyyyMMddHHmmss.0Z') }
        }
        Test-MtAdsecRecentObject | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '(?s)New GPO \| groupPolicyContainer.*newuser \| user' }
        Mock Invoke-AdsecLdapSearch { }
        Test-MtAdsecRecentObject | Should -BeTrue
    }

    Context '9014 password age reset' {
        BeforeEach {
            Mock Get-AdsecTier0Account {
                $entry = New-TestUserEntry -Name 'admin1' -Rid 1100 -Extra @{ pwdLastSet = (Get-TestFileTime 1) }
                $entry | Add-Member -NotePropertyName Sid -NotePropertyValue "$script:DomainSid-1100" -PassThru
            }
            Mock Invoke-AdsecLdapSearch {
                (New-TestUserEntry -Name 'svc-ok' -Rid 1600 -Extra @{ pwdLastSet = (Get-TestFileTime 1) })
                (New-TestUserEntry -Name 'svc-mustchange' -Rid 1601 -Extra @{ pwdLastSet = '0' })
            }
            $script:Now = [datetime]::UtcNow
            Mock Get-AdsecAttributeMetadata {
                switch -Wildcard ($DistinguishedName) {
                    'CN=admin1,*' { @{ pwdlastset = [pscustomobject]@{ Changed = $script:Now.AddDays(-1); OriginatingDc = 'DC01' }; unicodepwd = [pscustomobject]@{ Changed = $script:Now.AddDays(-400); OriginatingDc = 'DC01' } } }
                    'CN=svc-ok,*' { @{ pwdlastset = [pscustomobject]@{ Changed = $script:Now.AddDays(-1); OriginatingDc = 'DC01' }; unicodepwd = [pscustomobject]@{ Changed = $script:Now.AddDays(-1).AddSeconds(-1); OriginatingDc = 'DC01' } } }
                    default { $null }
                }
            }
        }

        It 'lists an account whose password age was reset long after the password changed' {
            Test-MtAdsecPasswordAgeReset | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 privileged or service' -and $Result -match 'admin1 \| Yes' -and $Result -notmatch 'svc-ok' -and $Result -notmatch 'svc-mustchange' }
            Should -Invoke Get-AdsecAttributeMetadata -Times 2 -Exactly
        }

        It 'reports Investigate when metadata cannot be read and nothing else is found' {
            Mock Get-AdsecAttributeMetadata { $null }
            Test-MtAdsecPasswordAgeReset | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match '2 account\(s\) could not be checked' }
        }
    }
}

Describe 'Change detection: 9015, 9016' -Skip:(-not $IsWindows) {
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

    Context '9015 UPN and account name collisions' {
        It 'lists an account whose UPN is another account''s name, including computers' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=Administrator,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'Administrator'; userPrincipalName = 'Administrator@lab.test'; objectClass = @('top', 'user') }
                New-TestEntry 'CN=bob,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'bob'; userPrincipalName = 'administrator'; objectClass = @('top', 'user') }
                New-TestEntry 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test' @{ sAMAccountName = 'DC01$'; userPrincipalName = $null; objectClass = @('top', 'computer') }
                New-TestEntry 'CN=eve,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'eve'; userPrincipalName = 'dc01'; objectClass = @('top', 'user') }
                New-TestEntry 'CN=self,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'self'; userPrincipalName = 'self'; objectClass = @('top', 'user') }
            }
            Test-MtAdsecUpnNameCollision | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| bob \|' -and $Result -match '\| eve \|' -and $Result -match 'DC01\$' -and $Result -notmatch '\| self \|' }
        }

        It 'passes when UPNs are normal' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=a,DC=lab,DC=test' @{ sAMAccountName = 'a'; userPrincipalName = 'a@lab.test' } }
            Test-MtAdsecUpnNameCollision | Should -BeTrue
        }
    }

    Context '9016 replication conflicts' {
        It 'lists conflict objects from both partitions' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry "CN=bob`nCNF:1234,CN=Users,DC=lab,DC=test" @{ objectClass = @('top', 'user'); whenCreated = '20260101000000.0Z' } } -ParameterFilter { $BaseDN -eq 'DC=lab,DC=test' }
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=x,CN=Configuration,DC=lab,DC=test' @{ sAMAccountName = '$DUPLICATE-1f4'; objectClass = @('top', 'user') } } -ParameterFilter { $BaseDN -like 'CN=Configuration*' }
            Test-MtAdsecReplicationConflict | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'bob CNF:1234' -and $text -match 'Duplicate account name' }
        }

        It 'passes when there are none' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecReplicationConflict | Should -BeTrue
        }
    }
}

Describe 'Change detection: 9011, 9014' -Skip:(-not $IsWindows) {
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

    It '9011 finds hidden characters in service principal names' {
        Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=svc,DC=lab,DC=test' @{ name = 'svc'; sAMAccountName = 'svc'; servicePrincipalName = @('http/web', "cifs/dc01$([char]0x200B)") } }
        Test-MtAdsecHiddenCharacterName | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'servicePrincipalName' }
    }

    It '9014 checks every enabled user when ADSEC.PasswordAgeResetAllUsers is true' {
        Mock Get-MtSetting { $true } -ParameterFilter { $Name -eq 'ADSEC.PasswordAgeResetAllUsers' }
        Mock Get-AdsecTier0Account { }
        Mock Invoke-AdsecLdapSearch { } -ParameterFilter { $Filter -notlike '*adminCount*' }
        Mock Invoke-AdsecLdapSearch { throw 'wrong filter' } -ParameterFilter { $Filter -like '*adminCount*' }
        { Test-MtAdsecPasswordAgeReset } | Should -Not -Throw
        Should -Invoke Invoke-AdsecLdapSearch -ParameterFilter { $Filter -notlike '*adminCount*' } -Times 1
    }
}
