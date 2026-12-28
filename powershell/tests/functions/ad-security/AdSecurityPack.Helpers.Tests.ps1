BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1

    # Server names for the tests of the helpers that read servers. None of them is a real host.
    $script:TestCa01 = 'ca01'
    $script:TestDc01 = 'dc01'
    $script:TestDc01Fqdn = 'dc01.lab.test'
    $script:TestDc01FqdnMixedCase = 'DC01.lab.test'
    $script:TestDc02 = 'dc02'
    $script:TestDc03 = 'dc03'
    $script:TestDc09Fqdn = 'dc09.lab.test'
}

Describe 'Get-AdsecSysvolPolicy' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:GetChanges = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2'
        $script:GetChangesAll = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
    }

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        $script:Stored = '\\lab.test\SysVol\lab.test\Policies\{AAAA}'
        Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN={AAAA},CN=Policies'; displayName = 'Test GPO'; cn = '{AAAA}'; gPCFileSysPath = $script:Stored } }
    }

    It 'reads from the connected domain controller first' {
        Mock Get-Item { [pscustomobject]@{ PSIsContainer = $true } }
        $gpo = Get-AdsecSysvolPolicy
        $gpo.Readable | Should -BeTrue
        $gpo.FileSysPath | Should -Be '\\dc01.lab.test\SysVol\lab.test\Policies\{AAAA}'
        Should -Invoke Get-Item -Times 1 -Exactly
    }

    It 'falls back to the stored domain path when the domain controller path fails' {
        Mock Get-Item { throw 'The network name cannot be found.' } -ParameterFilter { $LiteralPath -like '\\dc01*' }
        Mock Get-Item { [pscustomobject]@{ PSIsContainer = $true } } -ParameterFilter { $LiteralPath -like '\\lab.test*' }
        $gpo = Get-AdsecSysvolPolicy
        $gpo.Readable | Should -BeTrue
        $gpo.FileSysPath | Should -Be $script:Stored
    }

    It 'records every error when no path can be read' {
        Mock Get-Item { throw 'Access is denied.' }
        $gpo = Get-AdsecSysvolPolicy
        $gpo.Readable | Should -BeFalse
        $gpo.ReadError | Should -Match '\\\\dc01\.lab\.test.*Access is denied.*\|.*\\\\lab\.test.*Access is denied'
    }

    It 'reads a local folder path as stored' {
        $script:Stored = $TestDrive
        $gpo = Get-AdsecSysvolPolicy
        $gpo.Readable | Should -BeTrue
        $gpo.FileSysPath | Should -Be $TestDrive
    }
}

Describe 'Get-AdsecLdapContext on Linux and macOS' -Skip:$IsWindows {
    It 'returns nothing, before it connects or keeps any state' {
        Mock New-MtADLdapConnection { throw 'should not be called' }
        Get-AdsecLdapContext | Should -BeNullOrEmpty
        Should -Invoke New-MtADLdapConnection -Times 0 -Exactly
    }
}

Describe 'Flag decoders' {
    It 'names userAccountControl flags' {
        $flags = ConvertFrom-AdsecUserAccountControl -Value 0x10220
        $flags | Should -Contain 'PASSWD_NOTREQD'
        $flags | Should -Contain 'NORMAL_ACCOUNT'
        $flags | Should -Contain 'DONT_EXPIRE_PASSWORD'
        $flags | Should -Not -Contain 'ACCOUNTDISABLE'
    }

    It 'shows bits the table does not name as hexadecimal' {
        ConvertFrom-AdsecUserAccountControl -Value (0x200 -bor 0x80000000) | Should -Contain '0x80000000'
    }

    It 'names encryption types and reports an empty value as NotSet' {
        ConvertFrom-AdsecEncryptionType -Value 0x1C | Should -Be @('RC4-HMAC', 'AES128-CTS-HMAC-SHA1-96', 'AES256-CTS-HMAC-SHA1-96')
        ConvertFrom-AdsecEncryptionType -Value $null | Should -Be 'NotSet'
        ConvertFrom-AdsecEncryptionType -Value 0 | Should -Be 'NotSet'
    }

    It 'flags DES and RC4 as weak, AES-only as not, and an unset value as not' -TestCases @(
        @{ Value = 0x3; Rc4 = $true; Expected = $true }
        @{ Value = 0x4; Rc4 = $true; Expected = $true }
        @{ Value = 0x4; Rc4 = $false; Expected = $false }
        @{ Value = 0x18; Rc4 = $true; Expected = $false }
        @{ Value = $null; Rc4 = $true; Expected = $false }
    ) {
        Test-AdsecWeakEncryptionType -Value $Value -IncludeRc4 $Rc4 | Should -Be $Expected
    }

    It 'names trust attributes, direction and type' {
        ConvertFrom-AdsecTrustAttribute -Value 0x48 | Should -Be @('FOREST_TRANSITIVE', 'TREAT_AS_EXTERNAL')
        ConvertFrom-AdsecTrustDirection -Value 3 | Should -Be 'Bidirectional'
        ConvertFrom-AdsecTrustType -Value 2 | Should -Be 'Uplevel (Active Directory)'
    }
}

Describe 'Value converters' {
    It 'converts FILETIME and treats 0 and max as never' {
        ConvertFrom-AdsecFileTime -Value 133500000000000000 | Should -Be ([datetime]::FromFileTimeUtc(133500000000000000))
        ConvertFrom-AdsecFileTime -Value 0 | Should -BeNullOrEmpty
        ConvertFrom-AdsecFileTime -Value ([long]::MaxValue) | Should -BeNullOrEmpty
        ConvertFrom-AdsecFileTime -Value $null | Should -BeNullOrEmpty
    }

    It 'converts GeneralizedTime to UTC' {
        $date = ConvertFrom-AdsecGeneralizedTime -Value '20240131120000.0Z'
        $date | Should -Be ([datetime]::new(2024, 1, 31, 12, 0, 0, [DateTimeKind]::Utc))
        $date.Kind | Should -Be 'Utc'
        ConvertFrom-AdsecGeneralizedTime -Value 'garbage' | Should -BeNullOrEmpty
    }

    It 'converts SID and GUID bytes' -Skip:(-not $IsWindows) {
        $sid = "$script:DomainSid-1105"
        (ConvertTo-AdsecSid -Value (ConvertTo-TestSidBytes -Sid $sid)).Value | Should -Be $sid
        $guid = [guid]::NewGuid()
        ConvertTo-AdsecGuid -Value $guid.ToByteArray() | Should -Be $guid
        ConvertTo-AdsecGuid -Value 'not-a-guid' | Should -BeNullOrEmpty
    }

    It 'escapes LDAP filter values (RFC 4515)' {
        ConvertTo-AdsecLdapFilterValue -Value 'CN=a*b (c)\d' | Should -Be 'CN=a\2ab \28c\29\5cd'
        ConvertTo-AdsecLdapFilterValue -Value ([byte[]](0x01, 0xAB)) | Should -Be '\01\ab'
    }

    It 'turns a naming context into a DNS name' {
        ConvertTo-AdsecDnsName -DistinguishedName 'DC=corp,DC=contoso,DC=com' | Should -Be 'corp.contoso.com'
        ConvertTo-AdsecDnsName -DistinguishedName 'CN=Configuration,DC=contoso,DC=com' | Should -Be 'contoso.com'
    }

    It 'parses replication metadata, including the trailing NUL and the zero date' {
        $values = @(
            "<DS_REPL_ATTR_META_DATA><pszAttributeName>pwdLastSet</pszAttributeName><dwVersion>7</dwVersion><ftimeLastOriginatingChange>2025-06-01T10:00:00Z</ftimeLastOriginatingChange><usnOriginatingChange>12345</usnOriginatingChange><pszLastOriginatingDsaDN>CN=NTDS Settings,CN=DC01</pszLastOriginatingDsaDN></DS_REPL_ATTR_META_DATA>`0"
            '<DS_REPL_VALUE_META_DATA><pszAttributeName>member</pszAttributeName><pszObjectDn>CN=u1,DC=lab,DC=test</pszObjectDn><ftimeDeleted>1601-01-01T00:00:00Z</ftimeDeleted><ftimeCreated>2025-07-01T08:00:00Z</ftimeCreated><dwVersion>1</dwVersion></DS_REPL_VALUE_META_DATA>'
            'not xml'
        )
        $parsed = @(ConvertFrom-AdsecReplicationMetadata -Value $values)
        $parsed.Count | Should -Be 2
        $parsed[0].pszAttributeName | Should -Be 'pwdLastSet'
        $parsed[0].dwVersion | Should -Be 7
        $parsed[0].ftimeLastOriginatingChange | Should -Be ([datetime]::new(2025, 6, 1, 10, 0, 0, [DateTimeKind]::Utc))
        $parsed[1].ftimeDeleted | Should -BeNullOrEmpty
        $parsed[1].ftimeCreated.Year | Should -Be 2025
    }
}

Describe 'Security descriptors and ACEs' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:GetChangesAll = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
        $script:MemberAttr = [guid]'bf9679c0-0de6-11d0-a285-00aa003049e2'
        $script:UserClass = [guid]'bf967aba-0de6-11d0-a285-00aa003049e2'
    }

    It 'parses owner, flags and every ACE' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $acl -Sid 'S-1-5-11' -Mask 0x10
        $sd = Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl -Owner "$script:DomainSid-1200")
        $sd.Owner.Value | Should -Be "$script:DomainSid-1200"
        $sd.DaclPresent | Should -BeTrue
        $sd.Aces.Count | Should -Be 2
        $sd.Aces[0].ObjectType | Should -Be $script:GetChangesAll
        $sd.Aces[1].ObjectType | Should -Be ([guid]::Empty)
    }

    It 'evaluates which rights an ACE grants on its own object' -TestCases @(
        @{ Name = 'extended right, matching GUID'; Mask = 0x100; Type = 'ext'; Right = 'ControlAccess'; Ask = 'ext'; Expected = $true }
        @{ Name = 'extended right, other GUID'; Mask = 0x100; Type = 'member'; Right = 'ControlAccess'; Ask = 'ext'; Expected = $false }
        @{ Name = 'all extended rights'; Mask = 0x100; Type = $null; Right = 'ControlAccess'; Ask = 'ext'; Expected = $true }
        @{ Name = 'full control (expanded)'; Mask = 0xF01FF; Type = $null; Right = 'WriteOwner'; Ask = $null; Expected = $true }
        @{ Name = 'GENERIC_ALL bit'; Mask = 0x10000000; Type = $null; Right = 'ControlAccess'; Ask = 'ext'; Expected = $true }
        @{ Name = 'GENERIC_WRITE gives WriteProperty'; Mask = 0x40000000; Type = $null; Right = 'WriteProperty'; Ask = 'member'; Expected = $true }
        @{ Name = 'GENERIC_WRITE gives Self'; Mask = 0x40000000; Type = $null; Right = 'Self'; Ask = 'member'; Expected = $true }
        @{ Name = 'GENERIC_WRITE is not WriteDacl'; Mask = 0x40000000; Type = $null; Right = 'WriteDacl'; Ask = $null; Expected = $false }
        @{ Name = 'write one property'; Mask = 0x20; Type = 'member'; Right = 'WriteProperty'; Ask = 'member'; Expected = $true }
        @{ Name = 'read is not write'; Mask = 0x10; Type = $null; Right = 'WriteProperty'; Ask = 'member'; Expected = $false }
        @{ Name = 'WriteDacl'; Mask = 0x40000; Type = $null; Right = 'WriteDacl'; Ask = $null; Expected = $true }
        @{ Name = 'GenericAll needs full control'; Mask = 0x40000; Type = $null; Right = 'GenericAll'; Ask = $null; Expected = $false }
    ) {
        $guids = @{ ext = $script:GetChangesAll; member = $script:MemberAttr }
        $objectType = if ($Type) { $guids[$Type] } else { [guid]::Empty }
        $askType = if ($Ask) { $guids[$Ask] } else { [guid]::Empty }
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask $Mask -ObjectType $objectType
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        Test-AdsecAceGrantsRight -Ace $ace -Right $Right -ObjectType $askType | Should -Be $Expected
    }

    It 'ignores inherit-only ACEs on their own object' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask 0xF01FF -InheritOnly
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        $ace.InheritOnly | Should -BeTrue
        Test-AdsecAceGrantsRight -Ace $ace -Right GenericAll | Should -BeFalse
    }

    It 'applies an ACE scoped to a child class to its own object unless it is inherit-only' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask 0x20 -ObjectType $script:MemberAttr -InheritedObjectType $script:UserClass
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        $ace.InheritedObjectType | Should -Be $script:UserClass
        Test-AdsecAceGrantsRight -Ace $ace -Right WriteProperty -ObjectType $script:MemberAttr | Should -BeTrue
    }

    It 'never counts a deny ACE as granting' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask 0xF01FF -Deny
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        Test-AdsecAceGrantsRight -Ace $ace -Right WriteDacl | Should -BeFalse
        Get-AdsecAceRight -Ace $ace | Should -BeNullOrEmpty
    }

    It 'names the rights of an ACE, with object types from the GUID map' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask (0x20 -bor 0x40000) -ObjectType $script:MemberAttr
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        $map = @{ $script:MemberAttr.ToString() = [pscustomobject]@{ Name = 'member'; Kind = 'Attribute' } }
        $rights = Get-AdsecAceRight -Ace $ace -GuidMap $map
        $rights | Should -Contain 'WriteDacl'
        $rights | Should -Contain 'WriteProperty (member)'
        Get-AdsecAceRight -Ace $ace | Should -Contain "WriteProperty ($($script:MemberAttr))"
    }

    It 'names full control as GenericAll only' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1105" -Mask 0xF01FF
        $ace = (Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)).Aces[0]
        Get-AdsecAceRight -Ace $ace | Should -Be 'GenericAll'
    }
}

Describe 'Exclusions' {
    It 'matches distinguished names, SIDs and names without case' {
        Mock Get-MtSetting { @{ 'ADSEC.1001' = @('CN=Kiosk,OU=Shared,DC=lab,DC=test', 'S-1-5-21-1-2-3-1105') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        $exclusions = Get-AdsecExclusion -TestId 'ADSEC.1001'
        Test-AdsecExcluded -Exclusion $exclusions -Identifier 'cn=kiosk,ou=shared,dc=lab,dc=test' | Should -BeTrue
        Test-AdsecExcluded -Exclusion $exclusions -Identifier 'x', 'S-1-5-21-1-2-3-1105' | Should -BeTrue
        Test-AdsecExcluded -Exclusion $exclusions -Identifier 'someone-else' | Should -BeFalse
        Get-AdsecExclusion -TestId 'ADSEC.9999' | Should -BeNullOrEmpty
    }

    It 'reads exclusions from a config object as well as a hashtable' {
        Mock Get-MtSetting { [pscustomobject]@{ 'ADSEC.4001' = @('svc1') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        Get-AdsecExclusion -TestId 'ADSEC.4001' | Should -Be 'svc1'
    }
}

Describe 'Result formatting' {
    It 'escapes pipes and joins arrays' {
        Mock Get-MtSetting { 50 } -ParameterFilter { $Name -eq 'ADSEC.MaxRows' }
        $md = Format-AdsecResult -Summary 'Found.' -Rows @([pscustomobject]@{ A = 'x|y'; B = @('1', '2') })
        $md | Should -Match ([regex]::Escape('| x\|y | 1, 2 |'))
    }

    It 'shows a value in the tests as the report does, whatever the escaping adds' {
        $value = 'a_b (c) [d] <e> x@y.test http://www.z.test C:\Tools\*.exe `!~ &copy;'
        $escaped = Get-MtSafeMarkdown -Text $value
        $escaped | Should -Not -Be $value
        ConvertFrom-TestMarkdown $escaped | Should -BeExactly $value
    }

    It 'stops a directory value from showing as a link or an image' {
        Mock Get-MtSetting { 50 } -ParameterFilter { $Name -eq 'ADSEC.MaxRows' }
        $md = Format-AdsecResult -Summary 'Found.' -Rows @([pscustomobject]@{ A = '![x](https://attacker.example/p.png)' })
        $md | Should -Not -Match '!\['
        $md | Should -Match ([regex]::Escape('\!\[x\]'))
    }

    It 'caps the rows and says how many are hidden' {
        Mock Get-MtSetting { 2 } -ParameterFilter { $Name -eq 'ADSEC.MaxRows' }
        $rows = 1..5 | ForEach-Object { [pscustomobject]@{ N = $_ } }
        $md = Format-AdsecResult -Summary 'Found.' -Rows $rows
        $md | Should -Match 'Showing 2 of 5'
        $md | Should -Not -Match '\| 3 \|'
    }

    It 'returns only the summary when there are no rows' {
        (Format-AdsecResult -Summary 'Nothing found.').Trim() | Should -Be 'Nothing found.'
    }
}

Describe 'INI parsing' {
    It 'reads a UTF-16 security template' {
        $path = Join-Path $TestDrive 'GptTmpl.inf'
        "[Unicode]`r`nUnicode=yes`r`n[Registry Values]`r`nMACHINE\System\CurrentControlSet\Control\Lsa\NoLMHash=4,0`r`n; comment`r`n[Privilege Rights]`r`nSeDebugPrivilege = *S-1-5-32-544" |
            Set-Content -LiteralPath $path -Encoding Unicode
        $ini = Get-AdsecIniContent -Path $path
        $ini['Registry Values']['machine\system\currentcontrolset\control\lsa\nolmhash'] | Should -Be '4,0'
        $ini['Privilege Rights']['SeDebugPrivilege'] | Should -Be '*S-1-5-32-544'
    }
}

Describe 'Get-AdsecPrivilegedPrincipal' -Skip:(-not $IsWindows) {
    BeforeEach {
        # A fresh ConnectedAt per test, so the per-connection cache never carries over.
        $script:Context = New-TestLdapContext
        $script:Context.ConnectedAt = [datetime]::UtcNow.AddTicks((Get-Random -Maximum 100000))
        Mock Get-AdsecLdapContext { $script:Context }
        Mock Get-MtSetting { @('S-1-5-21-9-9-9-1234') } -ParameterFilter { $Name -eq 'ADSEC.ExtraTier0Sids' }

        $d = $script:DomainSid
        $script:Directory = @{
            "(objectSid=S-1-5-32-544)" = @{ DistinguishedName = 'CN=Administrators,CN=Builtin,DC=lab,DC=test' }
            "(objectSid=$d-512)"      = @{ DistinguishedName = 'CN=Domain Admins,CN=Users,DC=lab,DC=test' }
            "(objectSid=$d-516)"      = @{ DistinguishedName = 'CN=Domain Controllers,CN=Users,DC=lab,DC=test' }
            "(objectSid=$d-500)"      = @{ DistinguishedName = 'CN=Administrator,CN=Users,DC=lab,DC=test' }
        }
        $script:Members = @{
            # Administrators holds Domain Admins, so in-chain returns the nested group and its members.
            'CN=Administrators,CN=Builtin,DC=lab,DC=test' = @(
                @{ Sid = "$d-512"; Name = 'Domain Admins'; Class = 'group'; Uac = $null }
                @{ Sid = "$d-1105"; Name = 'alice'; Class = 'user'; Uac = 512 }
                @{ Sid = "$d-1106"; Name = 'bob-disabled'; Class = 'user'; Uac = 514 }
            )
            'CN=Domain Admins,CN=Users,DC=lab,DC=test'     = @(
                @{ Sid = "$d-1105"; Name = 'alice'; Class = 'user'; Uac = 512 }
                @{ Sid = "$d-1106"; Name = 'bob-disabled'; Class = 'user'; Uac = 514 }
            )
        }
        $script:PrimaryGroup = @{
            516 = @(@{ Sid = "$d-1000"; Name = 'DC01$'; Class = 'computer'; Uac = 532480 })
        }

        Mock Invoke-AdsecLdapSearch {
            $toEntry = {
                param($m)
                [pscustomobject]@{
                    DistinguishedName  = "CN=$($m.Name),DC=lab,DC=test"
                    objectSid          = ConvertTo-TestSidBytes -Sid $m.Sid
                    sAMAccountName     = $m.Name
                    objectClass        = @('top', $m.Class)
                    userAccountControl = $m.Uac
                }
            }
            if ($script:Directory.ContainsKey($Filter)) {
                return [pscustomobject]@{ DistinguishedName = $script:Directory[$Filter].DistinguishedName; objectSid = $null; sAMAccountName = 'x' }
            }
            if ($Filter -match '^\(memberOf:1\.2\.840\.113556\.1\.4\.1941:=(.+)\)$') {
                $dn = $Matches[1] -replace '\\2c', ','
                foreach ($m in @($script:Members[$dn])) { if ($m) { & $toEntry $m } }
                return
            }
            if ($Filter -match '^\(primaryGroupID=(\d+)\)$') {
                foreach ($m in @($script:PrimaryGroup[[int]$Matches[1]])) { if ($m) { & $toEntry $m } }
                return
            }
        }
    }

    It 'expands nested members and primary-group members, and records which groups they come through' {
        $p = Get-AdsecPrivilegedPrincipal
        $alice = $p.Members | Where-Object Name -EQ 'alice'
        $alice.Via | Should -Contain 'Administrators'
        $alice.Via | Should -Contain 'Domain Admins'
        $alice.Enabled | Should -BeTrue
        ($p.Members | Where-Object Name -EQ 'bob-disabled').Enabled | Should -BeFalse
        ($p.Members | Where-Object Name -EQ 'DC01$').Via | Should -Contain 'Domain Controllers'
    }

    It 'puts groups, members, well-known principals and extra SIDs in the SID set' {
        $p = Get-AdsecPrivilegedPrincipal
        foreach ($sid in 'S-1-5-32-544', "$script:DomainSid-512", "$script:DomainSid-519", "$script:DomainSid-1105", "$script:DomainSid-1000", 'S-1-5-18', 'S-1-5-9', 'S-1-5-21-9-9-9-1234') {
            $p.SidSet.Contains($sid) | Should -BeTrue -Because "$sid is Tier 0"
        }
        $p.SidSet.Contains("$script:DomainSid-1107") | Should -BeFalse
    }

    It 'treats the built-in Administrator and krbtgt accounts as privileged' {
        $p = Get-AdsecPrivilegedPrincipal
        $p.SidSet.Contains("$script:DomainSid-500") | Should -BeTrue
        $p.SidSet.Contains("$script:DomainSid-502") | Should -BeTrue
        $p.Groups.Name | Should -Contain 'Administrator'
    }

    It 'caches per connection' {
        $null = Get-AdsecPrivilegedPrincipal
        $null = Get-AdsecPrivilegedPrincipal
        Should -Invoke Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectSid=S-1-5-32-544)' } -Times 1 -Exactly
    }

    It 'notes forest-root groups it cannot expand when the root SID is unknown, and still treats their RIDs as privileged' {
        $script:Context = New-TestLdapContext -RootDomainSid $null
        $script:Context.ConnectedAt = [datetime]::UtcNow.AddDays(1)
        $p = Get-AdsecPrivilegedPrincipal
        $p.NotExpanded | Should -Contain 'Enterprise Admins'
        $p.NotExpanded | Should -Contain 'Schema Admins'
        Test-AdsecPrivilegedSid -Sid 'S-1-5-21-7-8-9-519' -Privileged $p | Should -BeTrue
        Test-AdsecPrivilegedSid -Sid 'S-1-5-21-7-8-9-1300' -Privileged $p | Should -BeFalse
    }

    It 'keeps operator-only members Tier 0 as objects but not as trusted holders of rights' {
        $d = $script:DomainSid
        $script:Directory["(objectSid=S-1-5-32-549)"] = @{ DistinguishedName = 'CN=Server Operators,CN=Builtin,DC=lab,DC=test' }
        $script:Members['CN=Server Operators,CN=Builtin,DC=lab,DC=test'] = @(
            @{ Sid = "$d-1300"; Name = 'Help Desk'; Class = 'group'; Uac = $null }
            @{ Sid = "$d-1301"; Name = 'carol'; Class = 'user'; Uac = 512 }
            @{ Sid = "$d-1105"; Name = 'alice'; Class = 'user'; Uac = 512 }
        )
        $p = Get-AdsecPrivilegedPrincipal
        foreach ($sid in "$d-1300", "$d-1301") {
            $p.SidSet.Contains($sid) | Should -BeTrue -Because "$sid is protected as Tier 0"
            $p.TrusteeSidSet.Contains($sid) | Should -BeFalse -Because "$sid is Tier 0 only through Server Operators"
            Test-AdsecPrivilegedSid -Sid $sid -Privileged $p | Should -BeTrue
            Test-AdsecPrivilegedSid -Sid $sid -Privileged $p -AsTrustee | Should -BeFalse
        }
        $p.OperatorOnly | Should -Contain "$d-1300"
        foreach ($sid in 'S-1-5-32-549', "$d-1105", "$d-512", 'S-1-5-21-9-9-9-1234') {
            Test-AdsecPrivilegedSid -Sid $sid -Privileged $p -AsTrustee | Should -BeTrue -Because "$sid is trusted"
        }
    }
}

Describe 'Get-AdsecControlRight' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"
        $script:Helpdesk = "$script:DomainSid-2100"
        $script:Guid = @{
            KeyCredentialLink = [guid]'5b47d60f-6090-40b2-9f37-2a4de88f3063'
            Member            = [guid]'bf9679c0-0de6-11d0-a285-00aa003049e2'
            ForceChange       = [guid]'00299570-246d-11d0-a768-00aa006e0529'
            Computer          = [guid]'bf967a86-0de6-11d0-a285-00aa003049e2'
            User              = [guid]'bf967aba-0de6-11d0-a285-00aa003049e2'
            Laps              = [guid]'11111111-2222-3333-4444-555555555555'
            Dmsa              = [guid]'66666666-7777-8888-9999-000000000000'
            PersonalInfo      = [guid]'77b5b886-944a-11d1-aebd-0000f80367c1'
        }

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-18', "$script:DomainSid-516") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestMap {
            param([hashtable] $Names = @{})
            $byGuid = @{}; $byName = @{}
            foreach ($name in $Names.Keys) {
                $byName[$name] = $Names[$name].Guid
                $byGuid[$Names[$name].Guid.ToString()] = [pscustomobject]@{ Name = $name; Kind = $Names[$name].Kind; PropertySet = $Names[$name].Set }
            }
            [pscustomobject]@{ ByGuid = $byGuid; ByName = $byName }
        }

        function New-TestDescriptor {
            param([scriptblock] $Build, [string] $Owner = $script:Da, [switch] $Protected)
            $acl = New-TestAcl
            & $Build $acl
            Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl -Owner $Owner -Protected:$Protected)
        }

        function New-TestAce {
            param([int] $Mask, [guid] $ObjectType = [guid]::Empty, [switch] $InheritOnly, [switch] $Deny, [switch] $Inherited, [guid] $InheritedObjectType = [guid]::Empty)
            [pscustomobject]@{
                Sid = [System.Security.Principal.SecurityIdentifier]$script:Helpdesk; AceQualifier = if ($Deny) { 'AccessDenied' } else { 'AccessAllowed' }
                AccessMask = $Mask; ObjectType = $ObjectType; InheritedObjectType = $InheritedObjectType; IsInherited = [bool]$Inherited; InheritOnly = [bool]$InheritOnly; InheritanceFlags = 'None'
            }
        }
    }

    BeforeEach { Mock Get-AdsecSchemaGuidMap { $null } }

    It 'reports full control alone' {
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0xF01FF) | Should -Be 'GenericAll'
    }

    It 'reports writing every property, a sensitive property, and nothing for an unrelated one' {
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x20) | Should -Be 'WriteProperty (all properties)'
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x20 -ObjectType $script:Guid.KeyCredentialLink) | Should -Be 'WriteProperty (msDS-KeyCredentialLink)'
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x20 -ObjectType ([guid]::NewGuid())) | Should -BeNullOrEmpty
    }

    It 'counts a property granted through its property set' {
        Mock Get-AdsecSchemaGuidMap { New-TestMap -Names @{ 'member' = @{ Guid = $script:Guid.Member; Kind = 'Attribute'; Set = $script:Guid.PersonalInfo } } }
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x20 -ObjectType $script:Guid.PersonalInfo) | Should -Be 'WriteProperty (member)'
    }

    It 'expands GENERIC_WRITE, and names extended rights and child classes' {
        $rights = Get-AdsecControlRight -Ace (New-TestAce -Mask 0x40000000)
        $rights | Should -Contain 'WriteProperty (all properties)'
        $rights | Should -Contain 'Self (add self to group)'
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x100 -ObjectType $script:Guid.ForceChange) | Should -Be 'ControlAccess (User-Force-Change-Password)'
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x1 -ObjectType $script:Guid.Computer) -ChildClass 'computer' | Should -Be 'CreateChild (computer)'
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x1 -ObjectType $script:Guid.Computer) | Should -BeNullOrEmpty
    }

    It 'ignores deny entries, and inherit-only entries unless asked' {
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0xF01FF -Deny) | Should -BeNullOrEmpty
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x40000 -InheritOnly) | Should -BeNullOrEmpty
        Get-AdsecControlRight -Ace (New-TestAce -Mask 0x40000 -InheritOnly) -IncludeInheritOnly | Should -Be 'WriteDacl'
    }
}

Describe 'Get-AdsecControlPrincipal' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"
        $script:Helpdesk = "$script:DomainSid-2100"
        $script:Guid = @{
            KeyCredentialLink = [guid]'5b47d60f-6090-40b2-9f37-2a4de88f3063'
            Member            = [guid]'bf9679c0-0de6-11d0-a285-00aa003049e2'
            ForceChange       = [guid]'00299570-246d-11d0-a768-00aa006e0529'
            Computer          = [guid]'bf967a86-0de6-11d0-a285-00aa003049e2'
            User              = [guid]'bf967aba-0de6-11d0-a285-00aa003049e2'
            Laps              = [guid]'11111111-2222-3333-4444-555555555555'
            Dmsa              = [guid]'66666666-7777-8888-9999-000000000000'
            PersonalInfo      = [guid]'77b5b886-944a-11d1-aebd-0000f80367c1'
        }

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-18', "$script:DomainSid-516") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestMap {
            param([hashtable] $Names = @{})
            $byGuid = @{}; $byName = @{}
            foreach ($name in $Names.Keys) {
                $byName[$name] = $Names[$name].Guid
                $byGuid[$Names[$name].Guid.ToString()] = [pscustomobject]@{ Name = $name; Kind = $Names[$name].Kind; PropertySet = $Names[$name].Set }
            }
            [pscustomobject]@{ ByGuid = $byGuid; ByName = $byName }
        }

        function New-TestDescriptor {
            param([scriptblock] $Build, [string] $Owner = $script:Da, [switch] $Protected)
            $acl = New-TestAcl
            & $Build $acl
            Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl -Owner $Owner -Protected:$Protected)
        }

        function New-TestAce {
            param([int] $Mask, [guid] $ObjectType = [guid]::Empty, [switch] $InheritOnly, [switch] $Deny, [switch] $Inherited, [guid] $InheritedObjectType = [guid]::Empty)
            [pscustomobject]@{
                Sid = [System.Security.Principal.SecurityIdentifier]$script:Helpdesk; AceQualifier = if ($Deny) { 'AccessDenied' } else { 'AccessAllowed' }
                AccessMask = $Mask; ObjectType = $ObjectType; InheritedObjectType = $InheritedObjectType; IsInherited = [bool]$Inherited; InheritOnly = [bool]$InheritOnly; InheritanceFlags = 'None'
            }
        }
    }

    BeforeEach {
        Mock Get-AdsecSchemaGuidMap { $null }
        $script:Model = New-TestModel
    }

    It 'leaves out Tier 0 and SELF, and reports a non-Tier 0 owner' {
        $descriptor = New-TestDescriptor -Owner $script:Helpdesk -Build {
            param($acl)
            Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF
            Add-TestObjectAce -Acl $acl -Sid 'S-1-5-10' -Mask 0x20
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-2200" -Mask 0x80000
        }
        $found = @(Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $script:Model -IncludeOwner)
        $found.Sid | Should -Be @("$script:DomainSid-2200", $script:Helpdesk)
        @($found | Where-Object Sid -EQ $script:Helpdesk).Rights | Should -Contain 'Owner (can change permissions)'
    }

    It 'skips inherited entries with -ExplicitOnly and filters by the class an entry applies to' {
        $descriptor = New-TestDescriptor -Build {
            param($acl)
            Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0x40000 -Inherited
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-2200" -Mask 0xF01FF -InheritOnly -InheritedObjectType $script:Guid.User
        }
        @(Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $script:Model -ExplicitOnly -IncludeInheritOnly).Sid | Should -Be "$script:DomainSid-2200"
        @(Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $script:Model -IncludeInheritOnly -AppliesToClass 'organizationalUnit').Sid | Should -Be $script:Helpdesk
    }
}

Describe 'AD CS template model' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"
        $script:DomainUsers = "$script:DomainSid-513"
        $script:Helpdesk = "$script:DomainSid-2100"
        $script:EnrollGuid = [guid]'0e10c968-78fb-11d2-90d4-00c04f79dc55'
        $script:NameFlagGuid = [guid]'ea1dddc4-60ff-416e-8cc0-17cee534bce7'
        $script:Base = 'CN=Public Key Services,CN=Services,CN=Configuration,DC=lab,DC=test'
        $script:Oid = @{ Client = '1.3.6.1.5.5.7.3.2'; Server = '1.3.6.1.5.5.7.3.1'; Any = '2.5.29.37.0'; Agent = '1.3.6.1.4.1.311.20.2.1' }

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-18', "$script:DomainSid-516", "$script:DomainSid-519") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestTemplateEntry {
            param(
                [string] $Name, [int] $Version = 2, [string] $NameFlag = '0', [string] $EnrollmentFlag = '0', [int] $Ra = 0,
                [string[]] $Eku = @($script:Oid.Client), [string[]] $Policy = @(), [int] $MinKey = 2048, [string] $RaPolicies = '',
                [string[]] $Enroll = @($script:DomainUsers), [string] $Writer, [string] $Owner = $script:Da
            )
            $acl = New-TestAcl
            Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF
            foreach ($sid in $Enroll) { Add-TestObjectAce -Acl $acl -Sid $sid -Mask 0x100 -ObjectType $script:EnrollGuid }
            if ($Writer) { Add-TestObjectAce -Acl $acl -Sid $Writer -Mask 0x20 -ObjectType $script:NameFlagGuid }
            [pscustomobject]@{
                DistinguishedName                      = "CN=$Name,CN=Certificate Templates,$script:Base"
                cn                                     = $Name
                displayName                            = "$Name display"
                'msPKI-Template-Schema-Version'        = "$Version"
                'msPKI-Certificate-Name-Flag'          = $NameFlag
                'msPKI-Enrollment-Flag'                = $EnrollmentFlag
                'msPKI-RA-Signature'                   = "$Ra"
                pKIExtendedKeyUsage                    = $Eku
                'msPKI-Certificate-Application-Policy' = if ($Version -ge 2) { $Eku } else { $null }
                'msPKI-Certificate-Policy'             = $Policy
                'msPKI-RA-Application-Policies'        = $RaPolicies
                'msPKI-Minimal-Key-Size'               = "$MinKey"
                nTSecurityDescriptor                   = ConvertTo-TestSecurityDescriptorBytes -Acl $acl -Owner $Owner
            }
        }

        function New-TestPkiState {
            param([object[]] $Entry = @(), [object[]] $Unpublished = @(), [object[]] $Policies = @(), [object[]] $Certificates = @(), [object[]] $NtAuth = @(), [switch] $NoCa)
            $templates = @(
                foreach ($e in $Entry) { ConvertTo-AdsecPkiTemplate -Entry $e -PublishedBy @('Lab CA') }
                foreach ($e in $Unpublished) { ConvertTo-AdsecPkiTemplate -Entry $e }
            )
            $cas = if ($NoCa) { @() } else {
                @([pscustomobject]@{ Name = 'Lab CA'; DistinguishedName = "CN=Lab CA,CN=Enrollment Services,$script:Base"; DnsHostName = 'ca01.lab.test'; Templates = @($Entry.cn); Certificates = $Certificates; Descriptor = $null; ComputerSid = [System.Security.Principal.SecurityIdentifier]"$script:DomainSid-1500" })
            }
            [pscustomobject]@{ Readable = $true; Base = $script:Base; Cas = $cas; Templates = $templates; GroupLinkedPolicies = $Policies; NtAuthCertificates = $NtAuth }
        }

        function New-TestCertificate {
            param([int] $KeySize, [System.Security.Cryptography.HashAlgorithmName] $Hash)
            $rsa = [System.Security.Cryptography.RSA]::Create($KeySize)
            $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=Lab Root', $rsa, $Hash, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
            $certificate = $request.CreateSelfSigned([datetimeoffset]::Now.AddDays(-1), [datetimeoffset]::Now.AddYears(1))
            , $certificate.RawData
        }
    }

    BeforeEach { Mock Get-AdsecSchemaGuidMap { $null } }

    It 'reads a negative name flag as unsigned and sees the requester-supplied subject' {
        $template = ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -NameFlag '-2113929215')
        $template.NameFlag | Should -Be 2181038081
        $template.SuppliesSubject | Should -BeTrue
        $template.Unguarded | Should -BeTrue
    }

    It 'treats a template with no EKU as any purpose and able to sign in' {
        $template = ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -Eku @())
        $template.NoEku | Should -BeTrue
        $template.AnyPurpose | Should -BeTrue
        $template.Authentication | Should -BeTrue
        Format-AdsecEku -Template $template | Should -Be 'None (any purpose)'
    }

    It 'sees manager approval, agent signatures and which templates accept enrollment agents' {
        (ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -EnrollmentFlag '2')).Unguarded | Should -BeFalse
        (ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -Version 1)).AcceptsEnrollmentAgent | Should -BeTrue
        (ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -Ra 1 -RaPolicies $script:Oid.Agent)).AcceptsEnrollmentAgent | Should -BeTrue
        (ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't')).AcceptsEnrollmentAgent | Should -BeFalse
    }

    It 'counts enrollees outside Tier 0 only' {
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        $template = ConvertTo-AdsecPkiTemplate -Entry (New-TestTemplateEntry -Name 't' -Enroll @($script:DomainUsers, $script:Da) -Writer $script:Helpdesk)
        @(Get-AdsecTemplateEnrollee -Template $template -Privileged (New-TestModel)).Sid | Should -Be $script:DomainUsers
    }

    It 'flags weak CA certificates and accepts strong ones' {
        Get-AdsecCertificateWeakness -Bytes (New-TestCertificate -KeySize 2048 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)) | Should -BeNullOrEmpty
        # .NET will not sign with SHA-1, so the weak certificate is weak by key size only.
        Get-AdsecCertificateWeakness -Bytes (New-TestCertificate -KeySize 1024 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)) | Should -Be 'RSA 1024-bit key'
        Get-AdsecCertificateWeakness -Bytes ([byte[]](1, 2, 3)) | Should -Be 'Unreadable'
    }

    It 'reads CAs and templates and records which CA publishes each template' {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecSessionCache { $script:TestCache }
        $script:TestCache = @{}
        Mock Get-AdsecObjectByDn { }
        Mock Invoke-AdsecLdapSearch { }
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Enrollment Services,*' } {
            [pscustomobject]@{ DistinguishedName = "CN=Lab CA,CN=Enrollment Services,$script:Base"; cn = 'Lab CA'; dNSHostName = $null; certificateTemplates = @('UserLab', 'Other'); cACertificate = [byte[]](1, 2, 3); nTSecurityDescriptor = $null }
        }
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Certificate Templates,*' } { New-TestTemplateEntry -Name 'UserLab'; New-TestTemplateEntry -Name 'Spare' }
        $state = Get-AdsecPkiState
        $state.Readable | Should -BeTrue
        $state.Cas[0].Certificates.Count | Should -Be 1
        ($state.Templates | Where-Object Name -EQ 'UserLab').PublishedBy | Should -Be 'Lab CA'
        ($state.Templates | Where-Object Name -EQ 'Spare').Published | Should -BeFalse
    }
}

Describe 'Change history helpers' {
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

    It 'reads per-value metadata, including removed members' {
        Mock Get-AdsecObjectByDn {
            [pscustomobject]@{
                DistinguishedName        = 'CN=Domain Admins,CN=Users,DC=lab,DC=test'
                'msDS-ReplValueMetaData' = @(
                    "<DS_REPL_VALUE_META_DATA><pszAttributeName>member</pszAttributeName><pszObjectDn>CN=eve,DC=lab,DC=test</pszObjectDn><ftimeDeleted>2026-12-10T10:00:00Z</ftimeDeleted><ftimeCreated>2026-12-10T09:00:00Z</ftimeCreated><dwVersion>2</dwVersion><ftimeLastOriginatingChange>2026-12-10T10:00:00Z</ftimeLastOriginatingChange><pszLastOriginatingDsaDN>CN=NTDS Settings,CN=DC01,CN=Servers,CN=Site,CN=Sites,CN=Configuration,DC=lab,DC=test</pszLastOriginatingDsaDN></DS_REPL_VALUE_META_DATA>`0"
                    '<DS_REPL_VALUE_META_DATA><pszAttributeName>member</pszAttributeName><pszObjectDn>CN=bob,DC=lab,DC=test</pszObjectDn><ftimeDeleted>1601-01-01T00:00:00Z</ftimeDeleted><ftimeCreated>2020-01-01T00:00:00Z</ftimeCreated><dwVersion>1</dwVersion><ftimeLastOriginatingChange>2020-01-01T00:00:00Z</ftimeLastOriginatingChange><pszLastOriginatingDsaDN>CN=NTDS Settings\0ADEL:abc,CN=OLDDC,CN=Servers,CN=Site,CN=Sites,CN=Configuration,DC=lab,DC=test</pszLastOriginatingDsaDN></DS_REPL_VALUE_META_DATA>'
                )
            }
        }
        $values = (Get-AdsecValueMetadata -DistinguishedName 'CN=Domain Admins,CN=Users,DC=lab,DC=test').Values
        $values.Count | Should -Be 2
        $values[0].Removed | Should -Be ([datetime]'2026-12-10T10:00:00Z').ToUniversalTime()
        $values[0].OriginatingDc | Should -Be 'DC01'
        $values[1].Removed | Should -BeNullOrEmpty
        $values[1].OriginatingDc | Should -Be 'OLDDC (removed)'
    }

    It 'returns no values for a group that never had members' {
        Mock Get-AdsecObjectByDn { [pscustomobject]@{ DistinguishedName = 'CN=Replicator,CN=Builtin,DC=lab,DC=test'; 'msDS-ReplValueMetaData' = $null } }
        $metadata = Get-AdsecValueMetadata -DistinguishedName 'CN=Replicator,CN=Builtin,DC=lab,DC=test'
        $metadata | Should -Not -BeNullOrEmpty
        $metadata.Values.Count | Should -Be 0
        ConvertFrom-AdsecReplicationMetadata -Value @($null) | Should -BeNullOrEmpty
    }

    It 'returns $null when the object cannot be read' {
        Mock Get-AdsecObjectByDn { }
        Get-AdsecValueMetadata -DistinguishedName 'CN=x' | Should -BeNullOrEmpty
        Get-AdsecAttributeMetadata -DistinguishedName 'CN=x' | Should -BeNullOrEmpty
    }

    It 'reads a deleted member from Deleted Objects: name, SID and deletion time' -Skip:(-not $IsWindows) {
        Mock Get-AdsecSessionCache { $script:TestCache }
        $script:TestCache = @{}
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $IncludeDeleted } {
            [pscustomobject]@{ DistinguishedName = $BaseDN; sAMAccountName = 'oldadmin'; 'msDS-LastKnownRDN' = 'oldadmin'; objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-4000"); lastKnownParent = 'CN=Users,DC=lab,DC=test'
                'msDS-ReplAttributeMetaData' = '<DS_REPL_ATTR_META_DATA><pszAttributeName>isDeleted</pszAttributeName><dwVersion>1</dwVersion><ftimeLastOriginatingChange>2026-12-15T08:00:00Z</ftimeLastOriginatingChange><pszLastOriginatingDsaDN>CN=NTDS Settings,CN=DC01,CN=Servers,CN=S,CN=Sites,CN=Configuration,DC=lab,DC=test</pszLastOriginatingDsaDN></DS_REPL_ATTR_META_DATA>'
            }
        }
        $dn = 'CN=oldadmin\0ADEL:d957dc7c-5c09-4f1b-b0d9-ed4846862224,CN=Deleted Objects,DC=lab,DC=test'
        $member = Get-AdsecMemberInfo -DistinguishedName $dn
        $member.IsDeleted | Should -BeTrue
        $member.Readable | Should -BeTrue
        $member.DeletedAt | Should -Be ([datetime]'2026-12-15T08:00:00Z').ToUniversalTime()
        $member.Label | Should -Match '^oldadmin \(deleted 2026-12-15'
        $member.Ids | Should -Contain "$script:DomainSid-4000"
        $null = Get-AdsecMemberInfo -DistinguishedName $dn
        Should -Invoke Invoke-AdsecLdapSearch -Times 1 -Exactly
    }

    It 'still names a deleted member it cannot read, and a live one' {
        Mock Get-AdsecSessionCache { $script:TestCache }
        $script:TestCache = @{}
        Mock Invoke-AdsecLdapSearch { throw 'insufficient access' }
        $member = Get-AdsecMemberInfo -DistinguishedName 'CN=ghost\0ADEL:11111111-2222-3333-4444-555555555555,CN=Deleted Objects,DC=lab,DC=test'
        $member.Label | Should -Be 'ghost (deleted)'
        $member.Readable | Should -BeFalse
        $member.DeletedAt | Should -BeNullOrEmpty
        (Get-AdsecMemberInfo -DistinguishedName 'CN=bob,CN=Users,DC=lab,DC=test').Label | Should -Be 'bob'
    }

    It 'finds hidden characters and shows them' {
        Get-AdsecHiddenCharacter -Text 'Domain Admins' | Should -BeNullOrEmpty
        Get-AdsecHiddenCharacter -Text "Domain$([char]0x00A0)Admins$([char]0x200B)" | Should -Be @('U+00A0', 'U+200B')
        ConvertTo-AdsecVisibleText -Text "adm$([char]0x200B)in" | Should -Be 'adm[U+200B]in'
    }

    It 'reduces look-alike names to the same skeleton' {
        $plain = ConvertTo-AdsecNameSkeleton -Text 'Administrator'
        ConvertTo-AdsecNameSkeleton -Text "$([char]0x0410)dministrator" | Should -Be $plain
        ConvertTo-AdsecNameSkeleton -Text "Admini$([char]0x200B)strator" | Should -Be $plain
        ConvertTo-AdsecNameSkeleton -Text "Domain$([char]0x3000)Admins" | Should -Be 'domain admins'
        ConvertTo-AdsecNameSkeleton -Text 'Administrators' | Should -Not -Be $plain
    }

    It 'returns all values when the server gave the last range at once' {
        $attribute = [System.DirectoryServices.Protocols.DirectoryAttribute]::new('member;range=0-*', [object[]]@('a', 'b', 'c'))
        @(Get-AdsecRangedValue -Connection 'unused' -DistinguishedName 'CN=g' -Name 'member' -First $attribute -FirstName 'member;range=0-*' -Type ([string])) | Should -Be @('a', 'b', 'c')
    }
}

Describe 'Duration formatting' {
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

    It 'formats durations readably' {
        Format-AdsecDuration -Hours 0.001 | Should -Be 'under a minute'
        Format-AdsecDuration -Hours (1 / 60) | Should -Be '1 minute'
        Format-AdsecDuration -Hours 0.5 | Should -Be '30 minutes'
        Format-AdsecDuration -Hours 0.995 | Should -Be '1.0 hours'
    }
}

Describe 'Group Policy file helpers' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-32-551', "$script:DomainSid-516", "$script:DomainSid-500") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        $script:Template = "[Unicode]`r`nUnicode=yes`r`n"
    }

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
    }

    It 'parses a Registry.pol file: DWORD and string values' {
        $bytes = New-TestRegistryPol -Entries @(
            @{ Key = 'Software\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 4; Value = 1 }
            @{ Key = 'Software\Policies\Test'; Name = 'Path'; Type = 1; Value = 'C:\x' }
        )
        $entries = @(ConvertFrom-AdsecRegistryPol -Bytes $bytes)
        $entries.Count | Should -Be 2
        $entries[0].ValueName | Should -Be 'EnableMulticast'
        $entries[0].Value | Should -Be 1
        $entries[1].Value | Should -Be 'C:\x'
    }

    It 'refuses a file without the PReg header' {
        { ConvertFrom-AdsecRegistryPol -Bytes ([byte[]](1, 2, 3, 4, 5, 6, 7, 8)) } | Should -Throw '*PReg*'
    }

    It 'finds a registry value set through Administrative Templates or Preferences, and skips deletes' {
        $xml = '<?xml version="1.0" encoding="utf-8"?><RegistrySettings clsid="{A3CCFC41-DFDB-43a5-8D26-0FE8B954DA51}">' +
        '<Registry clsid="{9CD4B2F4-923D-47f5-A062-E897DD1DAD50}" name="EnableMulticast"><Properties action="U" hive="HKEY_LOCAL_MACHINE" key="SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" name="EnableMulticast" type="REG_DWORD" value="00000001"/></Registry>' +
        '<Registry clsid="{9CD4B2F4-923D-47f5-A062-E897DD1DAD50}" name="EnableMulticast"><Properties action="D" hive="HKEY_LOCAL_MACHINE" key="SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" name="EnableMulticast" type="REG_DWORD" value="00000000"/></Registry>' +
        '</RegistrySettings>'
        $gpo = New-TestGpo -Name 'Both' -Files @{
            'Machine\Registry.pol'                     = (New-TestRegistryPol -Entries @(@{ Key = 'Software\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 4; Value = 0 }))
            'Machine\Preferences\Registry\Registry.xml' = $xml
        }
        $values = @(Get-AdsecGpoRegistryValue -Policy $gpo -Key 'Software\Policies\Microsoft\Windows NT\DNSClient' -ValueName 'EnableMulticast')
        $values.Count | Should -Be 2
        ($values | Where-Object Source -EQ 'Administrative Templates').Value | Should -Be 0
        ($values | Where-Object Source -EQ 'Group Policy Preferences').Value | Should -Be 1
    }

    It 'returns nothing for a GPO without the files' {
        $gpo = New-TestGpo -Name 'Empty'
        @(Get-AdsecGpoRegistryValue -Policy $gpo -Key 'Software\X' -ValueName 'Y').Count | Should -Be 0
        Read-AdsecGpoFile -Policy $gpo -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini | Should -BeNullOrEmpty
    }

    It 'picks the paths of a command line that can be checked' {
        $folder = Join-Path $TestDrive 'scripts'
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $folder 'run.cmd') -Value 'echo'
        Get-AdsecGpoPathCandidate -Command '\\fs01\scripts\a.cmd' -Parameters '' | Should -Be @('\\fs01\scripts\a.cmd')
        Get-AdsecGpoPathCandidate -Command 'run.cmd' -ScriptFolder $folder | Should -Be @((Join-Path $folder 'run.cmd'))
        @(Get-AdsecGpoPathCandidate -Command 'powershell.exe' -Parameters '-File \\fs01\share\b.ps1 -Verbose' -ScriptFolder $folder) | Should -Be @('\\fs01\share\b.ps1')
        @(Get-AdsecGpoPathCandidate -Command 'C:\Tools\c.cmd' -ScriptFolder $folder).Count | Should -Be 0
        @(Get-AdsecGpoPathCandidate -Command '%windir%\d.cmd' -ScriptFolder $folder).Count | Should -Be 0
    }
}

Describe 'Get-AdsecPathWriter' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:Da = "$script:DomainSid-512"

        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in $script:Da, 'S-1-5-32-544', 'S-1-5-32-551', "$script:DomainSid-516", "$script:DomainSid-500") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        $script:Template = "[Unicode]`r`nUnicode=yes`r`n"
    }

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Test-AdsecHostResolves { $true }
        $script:Model = New-TestModel
        $script:Folder = Join-Path $TestDrive 'share'
        New-Item -ItemType Directory -Path $script:Folder -Force | Out-Null
        $script:File = Join-Path $script:Folder 'tool.exe'
        Set-Content -LiteralPath $script:File -Value 'x'
        $script:FileAcl = New-TestFileSecurity -Allow @{ 'S-1-5-11' = 'ReadAndExecute'; 'S-1-5-32-544' = 'FullControl' }
        $script:FolderAcl = New-TestFileSecurity -Directory -Allow @{ 'S-1-5-11' = 'ReadAndExecute'; 'S-1-5-18' = 'FullControl' }
        Mock Get-Acl { $script:FileAcl } -ParameterFilter { $LiteralPath -eq $script:File }
        Mock Get-Acl { $script:FolderAcl } -ParameterFilter { $LiteralPath -eq $script:Folder }
    }

    It 'finds no writer with read-only access for users' {
        $result = Get-AdsecPathWriter -Path $script:File -Privileged $script:Model
        $result.Status | Should -Be 'Read'
        $result.Writers.Count | Should -Be 0
    }

    It 'lists modify rights on the file and ownership of the folder' {
        $script:FileAcl = New-TestFileSecurity -Allow @{ "$script:DomainSid-513" = 'Modify' }
        $script:FolderAcl = New-TestFileSecurity -Directory -Owner "$script:DomainSid-1105"
        $result = Get-AdsecPathWriter -Path $script:File -Privileged $script:Model
        $writers = @($result.Writers)
        $writers.Count | Should -Be 2
        ($writers | Where-Object Sid -EQ "$script:DomainSid-513").Rights | Should -Contain 'Write (file)'
        ($writers | Where-Object Sid -EQ "$script:DomainSid-1105").Rights | Should -Contain 'Owner (folder)'
    }

    It 'counts create-and-delete on the folder as replacing the file, and create alone when the file is missing' {
        $script:FolderAcl = New-TestFileSecurity -Directory -Allow @{ 'S-1-5-11' = 'CreateFiles, DeleteSubdirectoriesAndFiles' }
        (Get-AdsecPathWriter -Path $script:File -Privileged $script:Model).Writers[0].Rights | Should -Contain 'Replace the file (folder)'

        $script:FolderAcl = New-TestFileSecurity -Directory -Allow @{ 'S-1-5-11' = 'CreateFiles' }
        (Get-AdsecPathWriter -Path $script:File -Privileged $script:Model).Writers.Count | Should -Be 0
        $missing = Join-Path $script:Folder 'missing.exe'
        $result = Get-AdsecPathWriter -Path $missing -Privileged $script:Model
        $result.Writers[0].Rights | Should -Contain 'Create the missing file (folder)'
    }

    It 'ignores Tier 0, SYSTEM and service SIDs' {
        $script:FileAcl = New-TestFileSecurity -Allow @{ $script:Da = 'FullControl'; 'S-1-5-18' = 'FullControl'; 'S-1-5-80-1-2-3-4-5' = 'Modify' }
        (Get-AdsecPathWriter -Path $script:File -Privileged $script:Model).Writers.Count | Should -Be 0
    }

    It 'reports a server name that does not resolve' {
        Mock Test-AdsecHostResolves { $false }
        (Get-AdsecPathWriter -Path '\\ghost\share\x.cmd' -Privileged $script:Model).Status | Should -Be 'HostNotFound'
    }

    It 'reports a path that cannot be read as unreachable' {
        $result = Get-AdsecPathWriter -Path (Join-Path $TestDrive 'nowhere\x.cmd') -Privileged $script:Model
        $result.Status | Should -Be 'Unreachable'
    }
}

Describe 'Remote server helpers' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestCa([string] $Name = 'LAB-CA', [string] $HostName = 'ca01.lab.test') {
            [pscustomobject]@{ Name = $Name; DistinguishedName = "CN=$Name,CN=Enrollment Services,CN=Public Key Services,CN=Services,CN=Configuration,DC=lab,DC=test"; DnsHostName = $HostName }
        }

        function New-TestCaConfiguration {
            param([long] $InterfaceFlags = 0x241, [long] $EditFlags = 0x11014E, [string[]] $Disabled = @(), [byte[]] $Security, [string] $Status = 'Read')
            [pscustomobject]@{
                Status = $Status; Error = if ($Status -ne 'Read') { 'The RPC server is unavailable.' } else { $null }; Host = 'ca01.lab.test'; Key = 'x'
                InterfaceFlags = $InterfaceFlags; Security = $Security; PolicyModule = 'CertificateAuthority_MicrosoftDefault.Policy'
                EditFlags = $EditFlags; DisableExtensionList = $Disabled; SystemRoot = 'C:\Windows'
            }
        }

        # A CA security descriptor: CA_ACCESS_ADMIN = 1, CA_ACCESS_OFFICER = 2, read 256, enroll 512.
        function New-TestCaSecurity([hashtable] $Grants) {
            $acl = [System.Security.AccessControl.RawAcl]::new(2, $Grants.Count)
            foreach ($sid in $Grants.Keys) {
                $acl.InsertAce($acl.Count, [System.Security.AccessControl.CommonAce]::new('None', 'AccessAllowed', [int]$Grants[$sid], [System.Security.Principal.SecurityIdentifier]$sid, $false, $null))
            }
            $sd = [System.Security.AccessControl.RawSecurityDescriptor]::new('DiscretionaryAclPresent, SelfRelative', [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544', $null, $null, $acl)
            $bytes = [byte[]]::new($sd.BinaryLength); $sd.GetBinaryForm($bytes, 0)
            , $bytes
        }

        function New-TestDc([string] $Name) {
            [pscustomobject]@{ DistinguishedName = "CN=$Name,OU=Domain Controllers,DC=lab,DC=test"; dNSHostName = "$Name.lab.test"; sAMAccountName = "$Name`$"; IsReadOnly = $false }
        }
    }

    BeforeEach {
        $script:Context = New-TestLdapContext
        $script:Context | Add-Member -NotePropertyName CimSessions -NotePropertyValue @{} -Force
        $script:Context | Add-Member -NotePropertyName RemoteCredential -NotePropertyValue $null -Force
        Mock Get-AdsecLdapContext { $script:Context }
        $script:Cache = @{}
        Mock Get-AdsecSessionCache { $script:Cache }
    }

    It 'opens a CIM session over DCOM when WinRM fails, once per server' {
        Mock New-CimSession { throw 'WinRM cannot complete the operation.' } -ParameterFilter { -not $SessionOption }
        Mock New-CimSession { [pscustomobject]@{ Name = 'session' } } -ParameterFilter { $SessionOption }
        $first = Get-AdsecCimSession -ComputerName $script:TestDc01FqdnMixedCase
        $first.Protocol | Should -Be 'DCOM'
        $null = Get-AdsecCimSession -ComputerName $script:TestDc01Fqdn
        Should -Invoke New-CimSession -Times 2 -Exactly
    }

    It 'reports both errors when no CIM session can be opened' {
        Mock New-CimSession { throw 'nope' }
        $result = Get-AdsecCimSession -ComputerName $script:TestDc09Fqdn
        $result.Session | Should -BeNullOrEmpty
        $result.Error | Should -Match 'WinRM: nope DCOM: nope'
    }

    It 'maps registry provider return codes to statuses' {
        Mock Get-AdsecCimSession { [pscustomobject]@{ Session = 'stub'; Protocol = 'WinRM'; Error = $null } }
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; uValue = 2 } }
        $read = Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'V' -Type DWord
        $read.Status | Should -Be 'Read'
        $read.Value | Should -Be 2
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 2 } }
        (Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'V' -Type DWord).Status | Should -Be 'NotSet'
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
        (Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'V' -Type DWord).Status | Should -Be 'Denied'
        Mock Invoke-CimMethod { throw 'Provider failure' }
        (Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'V' -Type DWord).Status | Should -Be 'Unreachable'
    }

    It 'reads a value stored with another type than asked for, and names the value in errors' {
        Mock Get-AdsecCimSession { [pscustomobject]@{ Session = 'stub'; Protocol = 'WinRM'; Error = $null } }
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 1 } } -ParameterFilter { $MethodName -eq 'GetStringValue' }
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; sNames = @('Other', 'VulnerableChannelAllowList'); Types = @(4, 7) } } -ParameterFilter { $MethodName -eq 'EnumValues' }
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; sValue = @('O:BAG:BAD:(A;;RC;;;S-1-5-21-1-2-3-1500)', '') } } -ParameterFilter { $MethodName -eq 'GetMultiStringValue' }
        $read = Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'VulnerableChannelAllowList' -Type String
        $read.Status | Should -Be 'Read'
        @($read.Value) | Should -HaveCount 1
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; sNames = @('Other'); Types = @(4) } } -ParameterFilter { $MethodName -eq 'EnumValues' }
        (Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'VulnerableChannelAllowList' -Type String).Status | Should -Be 'NotSet'
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } } -ParameterFilter { $MethodName -eq 'EnumValues' }
        $failed = Get-AdsecRemoteRegistryValue -ComputerName $script:TestDc01 -Key 'SYSTEM\X' -ValueName 'VulnerableChannelAllowList' -Type String
        $failed.Status | Should -Be 'Unreachable'
        $failed.Error | Should -Match 'returned 1 for HKLM\\SYSTEM\\X \(value VulnerableChannelAllowList\)\.$'
    }

    It 'reads a CA configuration, finding the CA key by name' {
        Mock Get-AdsecRemoteRegistrySubKey { [pscustomobject]@{ Status = 'Read'; Names = @('Other', 'LAB-CA'); Error = $null } }
        Mock Get-AdsecRemoteRegistryValue {
            $value = switch ($ValueName) { 'InterfaceFlags' { 0x41 } 'Active' { 'CertificateAuthority_MicrosoftDefault.Policy' } 'SystemRoot' { 'C:\Windows' } 'EditFlags' { 0x40000 } 'DisableExtensionList' { @('1.3.6.1.4.1.311.25.2') } default { $null } }
            [pscustomobject]@{ Status = if ($null -eq $value) { 'NotSet' } else { 'Read' }; Value = $value; Error = $null }
        }
        $configuration = Get-AdsecCaConfiguration -Ca (New-TestCa)
        $configuration.Status | Should -Be 'Read'
        $configuration.Key | Should -Match 'Configuration\\LAB-CA$'
        $configuration.InterfaceFlags | Should -Be 0x41
        $configuration.EditFlags | Should -Be 0x40000
        $configuration.DisableExtensionList | Should -Contain '1.3.6.1.4.1.311.25.2'
        Should -Invoke Get-AdsecRemoteRegistryValue -ParameterFilter { $Key -match 'PolicyModules\\CertificateAuthority_MicrosoftDefault\.Policy$' -and $ValueName -eq 'EditFlags' }
    }

    It 'says when the server has no configuration for the CA' {
        Mock Get-AdsecRemoteRegistrySubKey { [pscustomobject]@{ Status = 'Read'; Names = @('A', 'B'); Error = $null } }
        $configuration = Get-AdsecCaConfiguration -Ca (New-TestCa)
        $configuration.Status | Should -Be 'NotFound'
        $configuration.Error | Should -Match 'found: A, B'
    }

    It 'builds administrative share paths' {
        Get-AdsecAdminSharePath -ComputerName $script:TestCa01 -LocalPath 'C:\Windows' | Should -Be '\\ca01\C$\Windows'
        Get-AdsecAdminSharePath -ComputerName $script:TestCa01 -LocalPath '%SystemRoot%' | Should -BeNullOrEmpty
    }

    Context 'web enrollment state' {
        BeforeEach {
            $script:Share = Join-Path $TestDrive 'ca01'
            Remove-Item -LiteralPath $script:Share -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -ItemType Directory -Path (Join-Path $script:Share 'System32\CertSrv\en-US') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $script:Share 'System32\inetsrv\config') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Share 'System32\CertSrv\en-US\certfnsh.asp') -Value 'x'
            Mock Get-AdsecAdminSharePath { $script:Share }
            function Set-TestIisConfig([string] $Location) {
                "<?xml version=`"1.0`" encoding=`"UTF-8`"?><configuration><system.webServer/>$Location</configuration>" |
                    Set-Content -LiteralPath (Join-Path $script:Share 'System32\inetsrv\config\applicationHost.config') -Encoding utf8
            }
        }

        It 'takes IIS defaults when CertSrv has no settings: HTTP allowed, no extended protection' {
            Set-TestIisConfig ''
            $web = Get-AdsecWebEnrollmentState -ComputerName $script:TestCa01 -SystemRoot 'C:\Windows'
            $web.Status | Should -Be 'Read'
            $web.Installed | Should -BeTrue
            $web.RequireSsl | Should -BeFalse
            $web.ExtendedProtection | Should -Be 'None'
        }

        It 'reads SSL and extended protection for CertSrv' {
            Set-TestIisConfig '<location path="Default Web Site/CertSrv"><system.webServer><security><access sslFlags="Ssl, SslNegotiateCert" /><authentication><windowsAuthentication enabled="true"><extendedProtection tokenChecking="Require" /></windowsAuthentication></authentication></security></system.webServer></location>'
            $web = Get-AdsecWebEnrollmentState -ComputerName $script:TestCa01 -SystemRoot 'C:\Windows'
            $web.RequireSsl | Should -BeTrue
            $web.ExtendedProtection | Should -Be 'Require'
        }

        It 'reports web enrollment as not installed without the pages' {
            Remove-Item -LiteralPath (Join-Path $script:Share 'System32\CertSrv') -Recurse -Force
            (Get-AdsecWebEnrollmentState -ComputerName $script:TestCa01 -SystemRoot 'C:\Windows').Installed | Should -BeFalse
        }

        It 'reports a share that cannot be read as unreachable' {
            Mock Get-AdsecAdminSharePath { Join-Path $TestDrive 'nowhere' }
            (Get-AdsecWebEnrollmentState -ComputerName $script:TestCa01 -SystemRoot 'C:\Windows').Status | Should -Be 'Unreachable'
        }
    }

    It 'tells an open named pipe from a missing one' {
        $name = "adsec-test-$([guid]::NewGuid().ToString('N'))"
        $server = [System.IO.Pipes.NamedPipeServerStream]::new($name, 'InOut', 1, 'Byte', 'Asynchronous')
        try {
            $null = $server.WaitForConnectionAsync()
            (Test-AdsecNamedPipe -ComputerName '.' -Name $name -TimeoutMilliseconds 2000).Status | Should -Be 'Open'
        } finally { $server.Dispose() }
        (Test-AdsecNamedPipe -ComputerName '.' -Name "$name-missing" -TimeoutMilliseconds 300).Status | Should -Be 'Absent'
    }

    It 'reads DNS zones, and tells a server without DNS from one that cannot be reached' {
        Mock Get-AdsecSessionCache { @{} }
        Mock Get-AdsecCimSession { [pscustomobject]@{ Session = 'stub'; Protocol = 'WinRM'; Error = $null } }
        Mock Get-CimInstance { [pscustomobject]@{ Name = 'lab.test'; ZoneType = 1; DsIntegrated = $true; AllowUpdate = 2; SecureSecondaries = 1; AutoCreated = $false; Reverse = $false } }
        $state = Get-AdsecDnsServerZone -ComputerName $script:TestDc01
        $state.Status | Should -Be 'Read'
        $state.Zones[0].SecureSecondaries | Should -Be 1
        Mock Get-CimInstance { throw 'Invalid namespace "root\MicrosoftDNS"' }
        (Get-AdsecDnsServerZone -ComputerName $script:TestDc02).Status | Should -Be 'NotDnsServer'
        Mock Get-CimInstance { throw 'The RPC server is unavailable.' }
        (Get-AdsecDnsServerZone -ComputerName $script:TestDc03).Status | Should -Be 'Unreachable'
    }
}

Describe 'Session cache' {
    BeforeAll {
        function New-TestModel {
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($sid in "$script:DomainSid-512", "$script:DomainSid-519", 'S-1-5-32-544', "$script:DomainSid-516") { [void]$set.Add($sid) }
            [pscustomobject]@{ Groups = @(); Members = @(); SidSet = $set; NotExpanded = @() }
        }

        function New-TestCa([string] $Name = 'LAB-CA', [string] $HostName = 'ca01.lab.test') {
            [pscustomobject]@{ Name = $Name; DistinguishedName = "CN=$Name,CN=Enrollment Services,CN=Public Key Services,CN=Services,CN=Configuration,DC=lab,DC=test"; DnsHostName = $HostName }
        }

        function New-TestCaConfiguration {
            param([long] $InterfaceFlags = 0x241, [long] $EditFlags = 0x11014E, [string[]] $Disabled = @(), [byte[]] $Security, [string] $Status = 'Read')
            [pscustomobject]@{
                Status = $Status; Error = if ($Status -ne 'Read') { 'The RPC server is unavailable.' } else { $null }; Host = 'ca01.lab.test'; Key = 'x'
                InterfaceFlags = $InterfaceFlags; Security = $Security; PolicyModule = 'CertificateAuthority_MicrosoftDefault.Policy'
                EditFlags = $EditFlags; DisableExtensionList = $Disabled; SystemRoot = 'C:\Windows'
            }
        }

        # A CA security descriptor: CA_ACCESS_ADMIN = 1, CA_ACCESS_OFFICER = 2, read 256, enroll 512.
        function New-TestCaSecurity([hashtable] $Grants) {
            $acl = [System.Security.AccessControl.RawAcl]::new(2, $Grants.Count)
            foreach ($sid in $Grants.Keys) {
                $acl.InsertAce($acl.Count, [System.Security.AccessControl.CommonAce]::new('None', 'AccessAllowed', [int]$Grants[$sid], [System.Security.Principal.SecurityIdentifier]$sid, $false, $null))
            }
            $sd = [System.Security.AccessControl.RawSecurityDescriptor]::new('DiscretionaryAclPresent, SelfRelative', [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544', $null, $null, $acl)
            $bytes = [byte[]]::new($sd.BinaryLength); $sd.GetBinaryForm($bytes, 0)
            , $bytes
        }

        function New-TestDc([string] $Name) {
            [pscustomobject]@{ DistinguishedName = "CN=$Name,OU=Domain Controllers,DC=lab,DC=test"; dNSHostName = "$Name.lab.test"; sAMAccountName = "$Name`$"; IsReadOnly = $false }
        }
    }

    BeforeEach { Mock Get-AdsecLdapContext { [pscustomobject]@{ Server = 'dc01'; ConnectedAt = [datetime]'2026-12-18'; Connection = 'x' } } }

    It 'keeps the cache within a run and empties it when a new run starts' {
        $runA = [pscustomobject]@{ Name = 'run A' }
        $script:Run = $runA
        Mock Get-MtSession { @{ MaesterConfig = $script:Run } }
        (Get-AdsecSessionCache)['probe'] = 1
        (Get-AdsecSessionCache)['probe'] | Should -Be 1
        $script:Run = [pscustomobject]@{ Name = 'run A' }   # equal content, but a new run
        (Get-AdsecSessionCache).ContainsKey('probe') | Should -BeFalse
        (Get-AdsecSessionCache)['probe'] = 2
        $script:Run = $null                                  # outside a run: keep what is there
        (Get-AdsecSessionCache)['probe'] | Should -Be 2
    }
}

Describe 'Get-AdsecForeignHost' -Skip:(-not $IsWindows) {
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

    BeforeAll {
        $script:Template = "[Unicode]`r`nUnicode=yes`r`n"
        $script:Inf = 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Get-AdsecCriticalGpoLink { $script:Critical }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecForestDnsName { 'lab.test' }
        Mock Test-AdsecHostResolves { $true }
        $script:Critical = @{}
        $script:Gpos = @()
        Mock Get-AdsecSysvolPolicy { $script:Gpos }
    }

    It 'Get-AdsecForeignHost places servers by DNS name' {
        Get-AdsecForeignHost -Path '\\fs1.lab.test\share\x' -ForestDomain 'lab.test' | Should -BeNullOrEmpty
        Get-AdsecForeignHost -Path '\\fs1\share\x' -ForestDomain 'lab.test' | Should -BeNullOrEmpty
        Get-AdsecForeignHost -Path '\\10.0.0.5\share\x' -ForestDomain 'lab.test' | Should -BeNullOrEmpty
        Get-AdsecForeignHost -Path '\\srv.other.example\share\x' -ForestDomain 'lab.test' | Should -Be 'other.example'
        Get-AdsecForeignHost -Path '\\srv.other.example\share\x' -ForestDomain @() | Should -BeNullOrEmpty
    }
}

Describe 'Get-AdsecCaConfiguration' -Skip:(-not $IsWindows) {
    BeforeAll {
        function New-TestCa([string] $Name = 'LAB-CA', [string] $HostName = 'ca01.lab.test') {
            [pscustomobject]@{ Name = $Name; DistinguishedName = "CN=$Name,CN=Enrollment Services,CN=Public Key Services,CN=Services,CN=Configuration,DC=lab,DC=test"; DnsHostName = $HostName }
        }

        function New-TestCaConfiguration {
            param($AuditFilter = 127, [string] $Status = 'Read')
            [pscustomobject]@{
                Status = $Status; Error = if ($Status -ne 'Read') { 'The RPC server is unavailable.' } else { $null }; Host = 'ca01.lab.test'; Key = 'x'
                InterfaceFlags = 0x241; AuditFilter = $AuditFilter; Security = $null; PolicyModule = 'CertificateAuthority_MicrosoftDefault.Policy'
                EditFlags = 0x11014E; DisableExtensionList = @(); SystemRoot = 'C:\Windows'
            }
        }
    }

    Context 'Get-AdsecCaConfiguration reads AuditFilter' {
        BeforeEach { Mock Get-AdsecLdapContext { New-TestLdapContext } }
        It 'returns the AuditFilter value with the rest of the configuration' {
            Mock Get-AdsecSessionCache { @{} }
            Mock Get-AdsecRemoteRegistrySubKey { [pscustomobject]@{ Status = 'Read'; Names = @('LAB-CA'); Error = $null } }
            Mock Get-AdsecRemoteRegistryValue {
                $value = switch ($ValueName) { 'AuditFilter' { 62 } 'InterfaceFlags' { 0x241 } 'Active' { $null } default { $null } }
                [pscustomobject]@{ Status = if ($null -eq $value) { 'NotSet' } else { 'Read' }; Value = $value; Error = $null }
            }
            (Get-AdsecCaConfiguration -Ca (New-TestCa)).AuditFilter | Should -Be 62
        }
    }
}

Describe 'Get-AdsecDcGpoOrder' -Skip:(-not $IsWindows) {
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

    Context 'Get-AdsecDcGpoOrder' {
        It 'orders enforced domain links first, then the Domain Controllers OU by link order, then the domain' {
            $policies = 'CN=Policies,CN=System,DC=lab,DC=test'
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq 'DC=lab,DC=test' } { New-TestEntry $DistinguishedName @{ gPLink = "[LDAP://cn={D2},$policies;0][LDAP://cn={E1},$policies;2][LDAP://cn={D1},$policies;0][LDAP://cn={X},$policies;1]" } }
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'OU=Domain Controllers*' } { New-TestEntry $DistinguishedName @{ gPLink = "[LDAP://cn={A2},$policies;0][LDAP://cn={A1},$policies;0]"; gPOptions = '0' } }
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN={*' } { New-TestEntry $DistinguishedName @{ flags = if ($DistinguishedName -like 'CN={A2}*') { '2' } else { '0' } } }
            $order = @(Get-AdsecDcGpoOrder)
            ($order.Guid -join ',') | Should -Be '{e1},{a1},{a2},{d1},{d2}'
            ($order | Where-Object Guid -eq '{a2}').ComputerDisabled | Should -BeTrue
        }

        It 'leaves out the domain''s unenforced links when the OU blocks inheritance' {
            $policies = 'CN=Policies,CN=System,DC=lab,DC=test'
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq 'DC=lab,DC=test' } { New-TestEntry $DistinguishedName @{ gPLink = "[LDAP://cn={D1},$policies;0][LDAP://cn={E1},$policies;2]" } }
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'OU=Domain Controllers*' } { New-TestEntry $DistinguishedName @{ gPLink = "[LDAP://cn={A1},$policies;0]"; gPOptions = '1' } }
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN={*' } { New-TestEntry $DistinguishedName @{ flags = '0' } }
            (@(Get-AdsecDcGpoOrder).Guid -join ',') | Should -Be '{e1},{a1}'
        }
    }
}
