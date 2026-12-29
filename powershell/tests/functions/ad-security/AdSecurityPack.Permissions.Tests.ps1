BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'ADSEC.4001 replication rights' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:GetChanges = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2'
        $script:GetChangesAll = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
    }

    BeforeEach {
        $script:Context = New-TestLdapContext
        Mock Get-AdsecLdapContext { $script:Context }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecObjectBySid { }

        $d = $script:DomainSid
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$d-516" -ObjectType $script:GetChanges
        Add-TestObjectAce -Acl $acl -Sid "$d-516" -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $acl -Sid 'S-1-5-32-544' -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $acl -Sid "$d-498" -ObjectType $script:GetChanges
        $script:BaseAcl = $acl
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $acl
        Mock Get-AdsecSecurityDescriptor { & (Get-Command Get-AdsecSecurityDescriptor -CommandType Function).ScriptBlock -Bytes $script:SdBytes } -ParameterFilter { $DistinguishedName }
    }

    It 'passes with only the default grants' {
        Test-MtAdsecUnexpectedReplicationRights | Should -BeTrue
    }

    It 'fails for a principal with Get-Changes-All, a principal with full control and an unresolved SID' {
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1105" -ObjectType $script:GetChanges
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1105" -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1500" -Mask 0xF01FF
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1101" -ObjectType $script:GetChangesAll
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Mock Resolve-AdsecSid { param($Sid) if ($Sid -like '*-1101') { $Sid } else { "name-of-$Sid" } }

        Test-MtAdsecUnexpectedReplicationRights | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $Result -match '3 principal' -and $Result -match "name-of-$script:DomainSid-1105" -and $Result -match "name-of-$script:DomainSid-1500" -and $Result -match 'Unresolved'
        }
    }

    It 'marks a user account with an SPN and says to remove its rights first' {
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1106" -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1107" -ObjectType $script:GetChangesAll
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Mock Get-AdsecObjectBySid {
            [pscustomobject]@{ objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1106"); objectClass = @('top', 'person', 'user'); servicePrincipalName = @('MSSQLSvc/sql01') }
            [pscustomobject]@{ objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1107"); objectClass = @('top', 'person', 'user'); servicePrincipalName = $null }
        }
        Test-MtAdsecUnexpectedReplicationRights | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $Result -match "name-of-$script:DomainSid-1106 \| $script:DomainSid-1106 \| Get-Changes-All \| Yes" -and $Result -match "$script:DomainSid-1107 \| Get-Changes-All \| No" -and $Result -match '1 of them are user accounts with a service principal name'
        }
    }

    It 'does not count Get-Changes alone, or an inherit-only grant' {
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1400" -ObjectType $script:GetChanges
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1300" -ObjectType $script:GetChangesAll -InheritOnly
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Test-MtAdsecUnexpectedReplicationRights | Should -BeTrue
    }

    It 'fails when a read-only domain controller group holds Get-Changes-All' {
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-521" -ObjectType $script:GetChangesAll
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-498" -ObjectType $script:GetChangesAll
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Test-MtAdsecUnexpectedReplicationRights | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 principal' -and $Result -match "name-of-$script:DomainSid-521" -and $Result -match "name-of-$script:DomainSid-498" }
    }

    It 'passes when the extra principal is excluded' {
        Add-TestObjectAce -Acl $script:BaseAcl -Sid "$script:DomainSid-1102" -ObjectType $script:GetChangesAll
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Mock Get-MtSetting { @{ 'ADSEC.4001' = @("name-of-$script:DomainSid-1102") } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        Test-MtAdsecUnexpectedReplicationRights | Should -BeTrue
    }

    It 'reports Investigate, never a pass, when the domain permissions cannot be read' {
        Mock Get-AdsecSecurityDescriptor { $null } -ParameterFilter { $DistinguishedName }
        Test-MtAdsecUnexpectedReplicationRights | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It 'says so when the forest root SID is unknown and treats root-RID grants as expected' {
        $script:Context = New-TestLdapContext -RootDomainSid $null
        Add-TestObjectAce -Acl $script:BaseAcl -Sid 'S-1-5-21-7-8-9-519' -Mask 0xF01FF
        $script:SdBytes = ConvertTo-TestSecurityDescriptorBytes -Acl $script:BaseAcl
        Test-MtAdsecUnexpectedReplicationRights | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'forest root' }
    }
}

Describe 'Permissions and ownership: 4002, 4003, 4005, 4006, 4008, 4009, 4011, 4013' -Skip:(-not $IsWindows) {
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
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecSchemaGuidMap { $null }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Invoke-AdsecLdapSearch { }
    }

    It '4002 fails for a non-Tier 0 principal that can change AdminSDHolder permissions, and passes with defaults' {
        $bad = New-TestDescriptor -Protected -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF; Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0x40000 }
        $good = New-TestDescriptor -Protected -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF }
        $script:Sd = $bad
        Mock Get-AdsecSecurityDescriptor { $script:Sd } -ParameterFilter { $DistinguishedName -like 'CN=AdminSDHolder,*' }
        Test-MtAdsecAdminSdHolderPermissions | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "name-of-$script:Helpdesk \| WriteDacl" }
        $script:Sd = $good
        Test-MtAdsecAdminSdHolderPermissions | Should -BeTrue
    }

    It '4002 investigates when AdminSDHolder cannot be read' {
        Mock Get-AdsecSecurityDescriptor { throw 'no such object' }
        Test-MtAdsecAdminSdHolderPermissions | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '4003 fails when AdminSDHolder inherits permissions' {
        $open = New-TestDescriptor -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF -Inherited }
        $closed = New-TestDescriptor -Protected -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF }
        $script:Sd = $open
        Mock Get-AdsecSecurityDescriptor { $script:Sd }
        Test-MtAdsecAdminSdHolderBlocksInherit | Should -BeFalse
        $script:Sd = $closed
        Test-MtAdsecAdminSdHolderBlocksInherit | Should -BeTrue
    }

    It '4005 fails when Enterprise Key Admins have full control of the domain' {
        $script:Sd = New-TestDescriptor -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-527" -Mask 0xF01FF; Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-526" -Mask 0x30 -ObjectType $script:Guid.KeyCredentialLink }
        Mock Get-AdsecSecurityDescriptor { $script:Sd }
        Test-MtAdsecKeyAdminsFullControl | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "$script:DomainSid-527" -and $Result -notmatch "$script:DomainSid-526 \|" }
    }

    It '4006 and 4007 report a non-Tier 0 owner and a shadow-credential writer on a domain controller' {
        Mock Get-AdsecTier0Object { [pscustomobject]@{ Sid = "$script:DomainSid-1000"; Name = 'DC01$'; DistinguishedName = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test'; ObjectClass = 'computer' } }
        $script:Sd = New-TestDescriptor -Owner $script:Helpdesk -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-2200" -Mask 0x20 -ObjectType $script:Guid.KeyCredentialLink }
        Mock Get-AdsecSecurityDescriptor { $script:Sd }
        Test-MtAdsecPrivilegedObjectOwner | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| DC01\$ \| computer \|' -and $Result -match "name-of-$script:Helpdesk" }
        Test-MtAdsecPrivilegedObjectControl | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'WriteProperty \(msDS-KeyCredentialLink\)' }
    }

    It '4008 reports a Tier 0 user with key credentials but not a domain controller' {
        Mock Get-AdsecTier0Account {
            [pscustomobject]@{ DistinguishedName = 'CN=da1,DC=lab,DC=test'; sAMAccountName = 'da1'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1800"; Via = 'Domain Admins'; 'msDS-KeyCredentialLink' = @([byte[]](1, 2), [byte[]](3, 4)) }
            [pscustomobject]@{ DistinguishedName = 'CN=DC01,DC=lab,DC=test'; sAMAccountName = 'DC01$'; objectClass = @('top', 'computer'); userAccountControl = '532480'; Sid = "$script:DomainSid-1000"; Via = 'Domain Controllers'; 'msDS-KeyCredentialLink' = [byte[]](1, 2) }
        }
        Test-MtAdsecPrivilegedShadowCredential | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| da1 \| Domain Admins \| 2 \|' -and $Result -notmatch 'DC01' }
    }

    It '4009 lists an explicit password-reset delegation on an OU but not an inherited one' {
        $script:Ou = New-TestDescriptor -Build {
            param($acl)
            Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0x100 -ObjectType $script:Guid.ForceChange -InheritOnly -InheritedObjectType $script:Guid.User
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-2200" -Mask 0xF01FF -Inherited
        }
        Mock Get-AdsecOrganizationalContainer { [pscustomobject]@{ DistinguishedName = 'OU=Staff,DC=lab,DC=test'; IsDomainRoot = $false; Descriptor = $script:Ou } }
        Test-MtAdsecRiskyDelegatedPermission | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'OU=Staff' -and $Result -match 'User-Force-Change-Password' -and $Result -notmatch '-2200' }
    }

    It '4011 counts the computers each non-Tier 0 principal can read the LAPS password of' {
        Mock Get-AdsecSchemaGuidMap { New-TestMap -Names @{ 'ms-Mcs-AdmPwd' = @{ Guid = $script:Guid.Laps; Kind = 'Attribute'; Set = $null } } }
        $specific = ConvertTo-TestSecurityDescriptorBytes -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x110 -ObjectType $script:Guid.Laps; , $a })
        $allRights = ConvertTo-TestSecurityDescriptorBytes -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x100; Add-TestObjectAce -Acl $a -Sid $script:Da -Mask 0xF01FF; , $a })
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*ms-Mcs-AdmPwdExpirationTime=*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=PC1,DC=lab,DC=test'; sAMAccountName = 'PC1$'; nTSecurityDescriptor = $specific }
            [pscustomobject]@{ DistinguishedName = 'CN=PC2,DC=lab,DC=test'; sAMAccountName = 'PC2$'; nTSecurityDescriptor = $allRights }
        }
        Test-MtAdsecLapsPasswordReaders | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "name-of-$script:Helpdesk \| 2 \| PC1\$, PC2\$ \|" }
    }

    It '4011 passes when LAPS is not in the schema' {
        Test-MtAdsecLapsPasswordReaders | Should -BeTrue
    }

    It '4013 flags create-all-children on an OU for Domain Users, but not full control limited to user objects' {
        Mock Get-AdsecSchemaGuidMap { New-TestMap -Names @{ 'msDS-DelegatedManagedServiceAccount' = @{ Guid = $script:Guid.Dmsa; Kind = 'Class'; Set = $null } } }
        $script:Ou = New-TestDescriptor -Build {
            param($acl)
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-513" -Mask 0x1
            Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0xF01FF -InheritOnly -InheritedObjectType $script:Guid.User
        }
        Mock Get-AdsecOrganizationalContainer { [pscustomobject]@{ DistinguishedName = 'OU=Apps,DC=lab,DC=test'; IsDomainRoot = $false; Descriptor = $script:Ou } }
        Test-MtAdsecBadSuccessorDmsa | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match "name-of-$script:DomainSid-513 \| CreateChild \(all classes\)" -and $text -notmatch "name-of-$script:Helpdesk" }
    }

    It '4013 passes when the schema has no dMSA class' {
        Test-MtAdsecBadSuccessorDmsa | Should -BeTrue
    }
}

Describe 'Permissions and ownership: 4014, 4015, 4016' -Skip:(-not $IsWindows) {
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

    It '4014 lists accounts without a readable primary group, and passes without any' {
        Mock Invoke-AdsecLdapSearch { New-TestUserEntry 'hidden' 1300 }
        Test-MtAdsecHiddenPrimaryGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'hidden \| user \| Yes' }
        Mock Invoke-AdsecLdapSearch { }
        Test-MtAdsecHiddenPrimaryGroup | Should -BeTrue
    }

    It '4015 lists the Add/Remove Replica right outside Tier 0, not other extended rights or Tier 0' {
        $acl = New-TestAcl
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-512" -Mask 0x100 -ObjectType '9923a32a-3607-11d2-b9be-0000f87a36b2'
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1400" -Mask 0x100 -ObjectType '9923a32a-3607-11d2-b9be-0000f87a36b2'
        Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1401" -Mask 0x100 -ObjectType '45ec5156-db7e-47bb-b53f-dbeb2d03c40f'
        $script:Descriptor = Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)
        Mock Get-AdsecSecurityDescriptor { $script:Descriptor } -ParameterFilter { $DistinguishedName }
        Test-MtAdsecInstallReplicaRight | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 principal' -and $text -match "name-of-$script:DomainSid-1400 \| ControlAccess \(DS-Install-Replica\)" -and $text -notmatch '-1401' }
    }

    Context '4016 DPAPI backup keys' {
        It 'lists explicit read and control rights outside Tier 0, not inherited reads or Tier 0' {
            $acl = New-TestAcl
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-512" -Mask 0x000F01FF
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1500" -Mask 0x10
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1501" -Mask 0x40000
            Add-TestObjectAce -Acl $acl -Sid 'S-1-5-11' -Mask 0x10 -Inherited
            $bytes = ConvertTo-TestSecurityDescriptorBytes -Acl $acl
            Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=BCKUPKEY_P Secret,CN=System,DC=lab,DC=test'; cn = 'BCKUPKEY_P Secret'; nTSecurityDescriptor = $bytes } }
            Test-MtAdsecDpapiBackupKeyAccess | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 permission' -and $text -match "BCKUPKEY_P Secret \| name-of-$script:DomainSid-1500 \| ReadProperty \(all properties\)" -and
                $text -match "name-of-$script:DomainSid-1501 \| WriteDacl" -and $text -notmatch 'S-1-5-11'
            }
        }

        It 'reports Investigate when no key object can be read' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecDpapiBackupKeyAccess | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
        }
    }
}

Describe 'Permissions and ownership: 4017, 4018' -Skip:(-not $IsWindows) {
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

    Context '4017 MicrosoftDNS container permissions' {
        BeforeEach {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=DnsAdmins,CN=Users,DC=lab,DC=test' @{ objectSid = ConvertTo-TestSidBytes -Sid "$script:DomainSid-1101" } }
            Mock Get-AdsecObjectByDn { New-TestEntry $DistinguishedName } -ParameterFilter { $DistinguishedName -like 'CN=MicrosoftDNS,CN=System,*' }
            Mock Get-AdsecObjectByDn { } -ParameterFilter { $DistinguishedName -notlike 'CN=MicrosoftDNS,CN=System,*' }
        }

        It 'lists explicit control rights outside Tier 0 but not DnsAdmins or inherited entries' {
            $acl = New-TestAcl
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-1101" -Mask 0x40000
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-4000" -Mask 0x40000
            Add-TestObjectAce -Acl $acl -Sid "$script:DomainSid-4001" -Mask 0x40000 -Inherited
            $script:Descriptor = Get-AdsecSecurityDescriptor -Bytes (ConvertTo-TestSecurityDescriptorBytes -Acl $acl)
            Mock Get-AdsecSecurityDescriptor { $script:Descriptor } -ParameterFilter { $DistinguishedName }
            Test-MtAdsecDnsContainerPermissions | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '-4000' -and $Result -notmatch '-1101' -and $Result -notmatch '-4001' }
        }

        It 'passes when no MicrosoftDNS container exists' {
            Mock Get-AdsecObjectByDn { } -ParameterFilter { $DistinguishedName -like 'CN=MicrosoftDNS,CN=System,*' }
            Test-MtAdsecDnsContainerPermissions | Should -BeTrue
        }

        It 'is Investigate when the permissions cannot be read' {
            Mock Get-AdsecSecurityDescriptor { $null } -ParameterFilter { $DistinguishedName }
            Test-MtAdsecDnsContainerPermissions | Should -BeNullOrEmpty
        }
    }

    Context '4018 OU accidental deletion protection' {
        It 'lists OUs without the deny-delete entry' {
            $protectedAcl = New-TestAcl
            Add-TestObjectAce -Acl $protectedAcl -Sid 'S-1-1-0' -Mask 0x10040 -Deny
            $openAcl = New-TestAcl
            Add-TestObjectAce -Acl $openAcl -Sid "$script:DomainSid-512" -Mask 0xF01FF
            $script:Protected = ConvertTo-TestSecurityDescriptorBytes -Acl $protectedAcl
            $script:Open = ConvertTo-TestSecurityDescriptorBytes -Acl $openAcl
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'OU=Safe,DC=lab,DC=test' @{ nTSecurityDescriptor = $script:Protected }
                New-TestEntry 'OU=Open,DC=lab,DC=test' @{ nTSecurityDescriptor = $script:Open }
            }
            Test-MtAdsecOuAccidentalDeletion | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'OU=Open' -and $Result -notmatch 'OU=Safe' }
        }

        It 'leaves out OUs that Windows refuses to delete, such as Domain Controllers' {
            $openAcl = New-TestAcl
            Add-TestObjectAce -Acl $openAcl -Sid "$script:DomainSid-512" -Mask 0xF01FF
            $script:Open = ConvertTo-TestSecurityDescriptorBytes -Acl $openAcl
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'OU=Domain Controllers,DC=lab,DC=test' @{ nTSecurityDescriptor = $script:Open; systemFlags = '-1946157056' } }
            Test-MtAdsecOuAccidentalDeletion | Should -BeTrue
        }

        It 'is Investigate when no descriptor can be read' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'OU=Hidden,DC=lab,DC=test' @{ nTSecurityDescriptor = $null } }
            Test-MtAdsecOuAccidentalDeletion | Should -BeNullOrEmpty
        }
    }
}

Describe 'Permissions and ownership: 4011' -Skip:(-not $IsWindows) {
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

    It '4011 counts a non-Tier 0 owner of a computer as a reader' {
        $laps = [guid]'aaaaaaaa-1111-2222-3333-444444444444'
        Mock Get-AdsecSchemaGuidMap { [pscustomobject]@{ ByName = @{ 'ms-Mcs-AdmPwd' = $laps }; ByGuid = @{ $laps.ToString() = [pscustomobject]@{ Name = 'ms-Mcs-AdmPwd'; Kind = 'Attribute'; PropertySet = $null } } } }
        $script:Owned = ConvertTo-TestSecurityDescriptorBytes -Acl (New-TestAcl) -Owner "$script:DomainSid-5000"
        Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=PC9,DC=lab,DC=test' @{ sAMAccountName = 'PC9$'; nTSecurityDescriptor = $script:Owned } } -ParameterFilter { $Filter -like '*AdmPwdExpirationTime=*' }
        Test-MtAdsecLapsPasswordReaders | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "name-of-$script:DomainSid-5000 \| 1 \| PC9\$ \| Owner" }
    }
}

Describe 'Permissions and ownership: 4019' -Skip:(-not $IsWindows) {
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

    Context '4019 BitLocker recovery key readers' {
        BeforeEach {
            $script:Helpdesk = "$script:DomainSid-3000"
            $script:Joiner = "$script:DomainSid-4000"
            $script:Pc1Sid = "$script:DomainSid-2001"
            Mock Get-AdsecSchemaGuidMap { New-TestSecretMap }
            # PC1's recovery object: owned by PC1 itself, readable by the help desk through control access.
            $script:Recovery1 = ConvertTo-TestSecurityDescriptorBytes -Owner $script:Pc1Sid -Acl (& {
                    $a = New-TestAcl
                    Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x100 -ObjectType $script:SecretGuid['msFVE-RecoveryPassword']
                    Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-512" -Mask 0xF01FF
                    , $a })
            # PC2's recovery object: only Tier 0 can read it, but PC2 is owned by the user who joined it.
            $script:Recovery2 = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-2002" -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-512" -Mask 0xF01FF; , $a })
            $script:Pc1 = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (New-TestAcl)
            $script:Pc2 = ConvertTo-TestSecurityDescriptorBytes -Owner $script:Joiner -Acl (New-TestAcl)
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msFVE-RecoveryInformation)' } {
                New-TestEntry 'CN=2026-01-01T00:00:00-00:00{11111111-1111-1111-1111-111111111111},CN=PC1,OU=Laptops,DC=lab,DC=test' @{ nTSecurityDescriptor = $script:Recovery1 }
                New-TestEntry 'CN=2026-01-02T00:00:00-00:00{22222222-2222-2222-2222-222222222222},CN=PC2,OU=Laptops,DC=lab,DC=test' @{ nTSecurityDescriptor = $script:Recovery2 }
            }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectCategory=computer)' } {
                New-TestEntry 'CN=PC1,OU=Laptops,DC=lab,DC=test' @{ sAMAccountName = 'PC1$'; objectSid = (ConvertTo-TestSidBytes $script:Pc1Sid); nTSecurityDescriptor = $script:Pc1 }
                New-TestEntry 'CN=PC2,OU=Laptops,DC=lab,DC=test' @{ sAMAccountName = 'PC2$'; objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-2002"); nTSecurityDescriptor = $script:Pc2 }
            }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*msTPM-InformationObject*' } { }
        }

        It 'lists control access on the recovery password and the owner of the computer, not the computer itself' {
            Test-MtAdsecBitLockerKeyReaders | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match "name-of-$script:Helpdesk \| 1 \| PC1\$ \| BitLocker recovery \| ControlAccess \(msFVE-RecoveryPassword\)" -and
                $text -match "name-of-$script:Joiner \| 1 \| PC2\$ \| BitLocker recovery \| Owner of the computer" -and
                $text -notmatch '-2001 ' -and $text -notmatch '-2002 '
            }
        }

        It 'reads TPM owner information on computers and in the TPM Devices container' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msFVE-RecoveryInformation)' } { }
            $script:Tpm = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0xF01FF; , $a })
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '*msTPM-InformationObject*' } {
                New-TestEntry 'CN=ABCDEF,CN=TPM Devices,DC=lab,DC=test' @{ objectClass = @('top', 'msTPM-InformationObject'); nTSecurityDescriptor = $script:Tpm }
            }
            Test-MtAdsecBitLockerKeyReaders | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "name-of-$script:Helpdesk \| 1 \| TPM ABCDEF \| TPM owner information \| GenericAll" }
        }

        It 'passes when only Tier 0 can read the recovery information' {
            $script:Pc2 = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (New-TestAcl)
            $script:Recovery1 = ConvertTo-TestSecurityDescriptorBytes -Owner $script:Pc1Sid -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-512" -Mask 0xF01FF; , $a })
            Test-MtAdsecBitLockerKeyReaders | Should -BeTrue
        }

        It 'says so plainly when no recovery or TPM information is stored' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msFVE-RecoveryInformation)' } { }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectCategory=computer)' } { }
            Test-MtAdsecBitLockerKeyReaders | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'No BitLocker recovery or TPM owner information is stored' -and $Result -notmatch ' 0 ' }
        }

        It 'passes when the BitLocker and TPM attributes are not in the schema' {
            Mock Get-AdsecSchemaGuidMap { [pscustomobject]@{ ByName = @{}; ByGuid = @{} } }
            Test-MtAdsecBitLockerKeyReaders | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'not in the schema' }
        }

        It 'is Investigate when no permissions can be read' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msFVE-RecoveryInformation)' } {
                New-TestEntry 'CN=x,CN=PC1,OU=Laptops,DC=lab,DC=test' @{ nTSecurityDescriptor = $null }
            }
            Test-MtAdsecBitLockerKeyReaders | Should -BeNullOrEmpty
        }
    }
}

Describe 'Permissions and ownership: 4020, 4021' -Skip:(-not $IsWindows) {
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

        function New-TestDc([string] $Name) {
            [pscustomobject]@{ DistinguishedName = "CN=$Name,OU=Domain Controllers,DC=lab,DC=test"; dNSHostName = "$Name.lab.test"; sAMAccountName = "$Name`$"; IsReadOnly = $false }
        }

        $script:SiteGuid = @{
            site           = [guid]'bf967ab3-0de6-11d0-a285-00aa003049e2'
            subnet         = [guid]'b7b13124-b82e-11d0-afee-0000f80367c1'
            siteLink       = [guid]'d50c2cde-8951-11d1-aebc-0000f80367c1'
            siteLinkBridge = [guid]'d50c2cdf-8951-11d1-aebc-0000f80367c1'
            siteObject     = [guid]'3e10944c-c354-11d0-aff8-0000f80367c1'
            siteList       = [guid]'d50c2cdc-8951-11d1-aebc-0000f80367c1'
            siteLinkList   = [guid]'d50c2cdd-8951-11d1-aebc-0000f80367c1'
        }

        function New-TestSiteMap {
            $byName = @{}; $byGuid = @{}
            foreach ($name in $script:SiteGuid.Keys) {
                $byName[$name] = $script:SiteGuid[$name]
                $kind = if ($name -in 'site', 'subnet', 'siteLink', 'siteLinkBridge') { 'Class' } else { 'Attribute' }
                $byGuid[$script:SiteGuid[$name].ToString()] = [pscustomobject]@{ Name = $name; Kind = $kind; PropertySet = $null }
            }
            [pscustomobject]@{ ByName = $byName; ByGuid = $byGuid }
        }
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '4020 site topology control' {
        BeforeEach {
            $script:Network = "$script:DomainSid-3100"
            $script:Joiner = "$script:DomainSid-3200"
            $script:Helpdesk = "$script:DomainSid-3300"
            Mock Get-AdsecSchemaGuidMap { New-TestSiteMap }
            $tier0Only = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-519" -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-519" -Mask 0xF01FF; , $a })
            $script:Objects = @(
                New-TestEntry 'CN=Sites,CN=Configuration,DC=lab,DC=test' @{ name = 'Sites'; objectClass = @('top', 'sitesContainer'); nTSecurityDescriptor = $tier0Only }
                # The network team may create subnets in the Subnets container.
                New-TestEntry 'CN=Subnets,CN=Sites,CN=Configuration,DC=lab,DC=test' @{ name = 'Subnets'; objectClass = @('top', 'subnetContainer'); nTSecurityDescriptor = (ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-519" -Acl (& {
                                $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Network -Mask 0x1 -ObjectType $script:SiteGuid.subnet; , $a })) }
                # A subnet owned by the user who created it; the help desk has only control access, which means nothing here.
                New-TestEntry 'CN=10.1.0.0/16,CN=Subnets,CN=Sites,CN=Configuration,DC=lab,DC=test' @{ name = '10.1.0.0/16'; objectClass = @('top', 'subnet'); nTSecurityDescriptor = (ConvertTo-TestSecurityDescriptorBytes -Owner $script:Joiner -Acl (& {
                                $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x100; , $a })) }
                New-TestEntry 'CN=DEFAULTIPSITELINK,CN=IP,CN=Inter-Site Transports,CN=Sites,CN=Configuration,DC=lab,DC=test' @{ name = 'DEFAULTIPSITELINK'; objectClass = @('top', 'siteLink'); nTSecurityDescriptor = (ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-519" -Acl (& {
                                $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Network -Mask 0x20 -ObjectType $script:SiteGuid.siteList; , $a })) }
            )
            Mock Invoke-AdsecLdapSearch { $script:Objects }
        }

        It 'lists owners, write access to site links and creating subnets, not control access alone' {
            Test-MtAdsecSiteTopologyControl | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 principal' -and
                $text -match "name-of-$script:Network \| 2 \| Container Subnets, Site link DEFAULTIPSITELINK \| CreateChild \(subnet\), WriteProperty \(siteList\)" -and
                $text -match "name-of-$script:Joiner \| 1 \| Subnet 10\.1\.0\.0/16 \| Owner" -and
                $text -notmatch '-3300'
            }
        }

        It 'passes when only Tier 0 controls the topology' {
            $script:Objects = @($script:Objects[0])
            Test-MtAdsecSiteTopologyControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'control the 1 subnet' }
        }

        It 'is Investigate when no permissions can be read' {
            $script:Objects = @(New-TestEntry 'CN=Sites,CN=Configuration,DC=lab,DC=test' @{ name = 'Sites'; objectClass = @('sitesContainer'); nTSecurityDescriptor = $null })
            Test-MtAdsecSiteTopologyControl | Should -BeNullOrEmpty
        }

        It 'is Investigate when the search fails' {
            Mock Invoke-AdsecLdapSearch { throw 'no such object' }
            Test-MtAdsecSiteTopologyControl | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'no such object' }
        }
    }

    Context '4021 unresolved SIDs' {
        BeforeEach {
            $script:Deleted = "$script:DomainSid-9999"
            $script:Untrusted = 'S-1-5-21-9-9-9-1105'
            $script:TrustedDomain = 'S-1-5-21-7-7-7'
            Mock Resolve-AdsecSid { param($Sid) if ([string]$Sid -eq $script:Deleted) { [string]$Sid } else { "name-of-$Sid" } }
            $script:Root = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (& {
                    $a = New-TestAcl
                    Add-TestObjectAce -Acl $a -Sid $script:Deleted -Mask 0x20
                    Add-TestObjectAce -Acl $a -Sid $script:Untrusted -Mask 0x20
                    Add-TestObjectAce -Acl $a -Sid "$script:TrustedDomain-1106" -Mask 0x20
                    Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-1200" -Mask 0x20
                    , $a })
            # An OU that inherits the root's entries (not repeated) and is owned by the deleted account.
            $script:Ou = ConvertTo-TestSecurityDescriptorBytes -Owner $script:Deleted -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Untrusted -Mask 0x20 -Inherited; , $a })
            $script:Gpo = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Deleted -Mask 0x20; , $a })
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=trustedDomain)' } { New-TestEntry 'CN=trusted.test,CN=System,DC=lab,DC=test' @{ trustPartner = 'trusted.test'; securityIdentifier = (ConvertTo-TestSidBytes $script:TrustedDomain) } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Scope -eq 'Base' } { New-TestEntry 'DC=lab,DC=test' @{ name = 'lab'; nTSecurityDescriptor = $script:Root } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=organizationalUnit)' } { New-TestEntry 'OU=Staff,DC=lab,DC=test' @{ name = 'Staff'; nTSecurityDescriptor = $script:Ou } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=groupPolicyContainer)' } { New-TestEntry 'CN={1},CN=Policies,CN=System,DC=lab,DC=test' @{ displayName = 'Workstations'; nTSecurityDescriptor = $script:Gpo } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=foreignSecurityPrincipal)' } {
                New-TestEntry 'CN=S-1-5-21-8-8-8-1300,CN=ForeignSecurityPrincipals,DC=lab,DC=test' @{ cn = 'S-1-5-21-8-8-8-1300'; memberOf = @('CN=App Users,OU=Groups,DC=lab,DC=test') }
                New-TestEntry "CN=$script:TrustedDomain-1301,CN=ForeignSecurityPrincipals,DC=lab,DC=test" @{ cn = "$script:TrustedDomain-1301"; memberOf = @('CN=App Users,OU=Groups,DC=lab,DC=test') }
                New-TestEntry 'CN=S-1-5-11,CN=ForeignSecurityPrincipals,DC=lab,DC=test' @{ cn = 'S-1-5-11'; memberOf = @('CN=Pre-Windows 2000 Compatible Access,CN=Builtin,DC=lab,DC=test') }
            }
        }

        It 'lists deleted accounts and untrusted domains in owners, explicit permissions and group memberships' {
            Test-MtAdsecUnresolvedSid | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '3 SID' -and
                $text -match "$script:Deleted \| Account not found in this domain \(deleted\) \| 3 \| .*GPO Workstations.*OU Staff \| Owner, Permission" -and
                $text -match "$script:Untrusted \| Domain not trusted \| 1 \| Domain lab\.test \| Permission" -and
                $text -match 'S-1-5-21-8-8-8-1300 \| Foreign security principal of a domain not trusted \| 1 \| Group App Users \| Group membership' -and
                $text -notmatch '7-7-7' -and $text -notmatch '-1200 ' -and $text -notmatch 'S-1-5-11 '
            }
        }

        It 'passes when every SID resolves or belongs to a trusted domain' {
            $script:Root = ConvertTo-TestSecurityDescriptorBytes -Owner "$script:DomainSid-512" -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid "$script:TrustedDomain-1106" -Mask 0x20; , $a })
            $script:Ou = $script:Root; $script:Gpo = $script:Root
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=foreignSecurityPrincipal)' } { }
            Test-MtAdsecUnresolvedSid | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\(3 object\(s\)\)' }
        }

        It 'is Investigate when the permissions cannot be read' {
            $script:Root = $null; $script:Ou = $null; $script:Gpo = $null
            Test-MtAdsecUnresolvedSid | Should -BeNullOrEmpty
        }

        It 'is Investigate when the domain SID is unknown' {
            Mock Get-AdsecLdapContext { New-TestLdapContext -DomainSid '' }
            Test-MtAdsecUnresolvedSid | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'SID of the domain' }
        }
    }
}

Describe 'Permissions and ownership: 4022, 4023, 4024, 4025, 4026' -Skip:(-not $IsWindows) {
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

    Context '4022 Domain Computers write permissions' {
        BeforeEach {
            $script:Dc = "$script:DomainSid-515"
            $script:Containers = @(
                [pscustomobject]@{ DistinguishedName = 'DC=lab,DC=test'; IsDomainRoot = $true; Descriptor = (Get-AdsecSecurityDescriptor -Bytes (New-TestSd -Aces @(@{ Sid = $script:Dc; Mask = 0x100; ObjectType = [guid]'edacfd8f-ffb3-11d1-b41d-00a0c968f939' }))) }
                [pscustomobject]@{ DistinguishedName = 'OU=Servers,DC=lab,DC=test'; IsDomainRoot = $false; Descriptor = (Get-AdsecSecurityDescriptor -Bytes (New-TestSd -Aces @(@{ Sid = $script:Dc; Mask = 0x20; InheritedObjectType = [guid]'bf967a86-0de6-11d0-a285-00aa003049e2'; InheritOnly = $true }))) }
                [pscustomobject]@{ DistinguishedName = 'OU=Child,OU=Servers,DC=lab,DC=test'; IsDomainRoot = $false; Descriptor = (Get-AdsecSecurityDescriptor -Bytes (New-TestSd -Aces @(@{ Sid = $script:Dc; Mask = 0x20; Inherited = $true }))) }
            )
            Mock Get-AdsecOrganizationalContainer { $script:Containers }
            Mock Get-AdsecTier0Object { }
            $script:Gpo = New-TestSd -Owner $script:Dc
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=groupPolicyContainer)' } { New-TestEntry 'CN={1},CN=Policies,CN=System,DC=lab,DC=test' @{ displayName = 'Servers'; nTSecurityDescriptor = $script:Gpo } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Scope -eq 'Base' } { New-TestEntry $BaseDN @{ nTSecurityDescriptor = (New-TestSd) } }
        }

        It 'lists explicit write permissions and ownership, not inherited entries or Apply Group Policy' {
            Test-MtAdsecDomainComputersWrite | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 object' -and $text -match 'OU=Servers,DC=lab,DC=test \| WriteProperty \(all\) \| objects of class bf967a86' -and
                $text -match 'GPO Servers \| Owner \(can change permissions\) \| this object' -and $text -notmatch 'OU=Child' -and $text -notmatch '\| DC=lab,DC=test \|'
            }
        }

        It 'passes when Domain Computers can change nothing' {
            $script:Containers = @($script:Containers[0])
            $script:Gpo = New-TestSd
            Test-MtAdsecDomainComputersWrite | Should -BeTrue
        }
    }

    Context '4023 DnsAdmins group permissions' {
        It 'lists a principal outside Tier 0 that can change members' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=DnsAdmins,CN=Users,DC=lab,DC=test' @{ objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-1101"); nTSecurityDescriptor = (New-TestSd -Aces @(@{ Sid = "$script:DomainSid-3000"; Mask = 0x20; ObjectType = [guid]'bf9679c0-0de6-11d0-a285-00aa003049e2' }, @{ Sid = "$script:DomainSid-512"; Mask = 0xF01FF })) } }
            Test-MtAdsecDnsAdminsControl | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 principal' -and $text -match "name-of-$script:DomainSid-3000 \| WriteProperty \(member\)" }
        }

        It 'passes when only Tier 0 principals control it' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=DnsAdmins,CN=Users,DC=lab,DC=test' @{ objectSid = (ConvertTo-TestSidBytes "$script:DomainSid-1101"); nTSecurityDescriptor = (New-TestSd -Aces @(@{ Sid = "$script:DomainSid-512"; Mask = 0xF01FF })) } }
            Test-MtAdsecDnsAdminsControl | Should -BeTrue
        }

        It 'passes as not applicable without DnsAdmins' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecDnsAdminsControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'no DnsAdmins group' }
        }
    }

    Context '4024 gMSA key material' {
        BeforeEach {
            $script:Key = New-TestSd -Owner "$script:DomainSid-519" -Aces @(@{ Sid = "$script:DomainSid-3100"; Mask = 0x10 }, @{ Sid = 'S-1-5-11'; Mask = 0x4 })
            $script:Container = New-TestSd -Owner "$script:DomainSid-519"
            $script:Gmsa = New-TestSd -Aces @(@{ Sid = "$script:DomainSid-3200"; Mask = 0x20 })
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Scope -eq 'Base' } { New-TestEntry $BaseDN @{ cn = 'Master Root Keys'; objectClass = @('top', 'container'); nTSecurityDescriptor = $script:Container } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msKds-ProvRootKey)' } { New-TestEntry "CN=abc,$BaseDN" @{ cn = 'abc'; objectClass = @('top', 'msKds-ProvRootKey'); nTSecurityDescriptor = $script:Key } }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msDS-GroupManagedServiceAccount)' } { New-TestEntry 'CN=gmsa-web,CN=Managed Service Accounts,DC=lab,DC=test' @{ sAMAccountName = 'gmsa-web$'; nTSecurityDescriptor = $script:Gmsa } }
        }

        It 'lists readers of a root key and writers of a gMSA, not list rights' {
            Test-MtAdsecGmsaKeyControl | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 permission' -and $text -match "KDS root key abc \| name-of-$script:DomainSid-3100 \| ReadProperty \(msKds-RootKeyData\)" -and
                $text -match "gMSA gmsa-web\$ \| name-of-$script:DomainSid-3200 \| WriteProperty \(all properties\)" -and $text -notmatch 'S-1-5-11'
            }
        }

        It 'passes when only Tier 0 principals hold these rights' {
            $script:Key = New-TestSd -Owner "$script:DomainSid-519"
            $script:Gmsa = New-TestSd
            Test-MtAdsecGmsaKeyControl | Should -BeTrue
        }

        It 'is Investigate when gMSAs exist but the root keys cannot be read' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Scope -eq 'Base' } { throw 'No such object' }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=msKds-ProvRootKey)' } { throw 'No such object' }
            Test-MtAdsecGmsaKeyControl | Should -BeNullOrEmpty
        }
    }

    Context '4025 GPO link rights on OUs holding Tier 0 objects' {
        BeforeEach {
            Mock Get-AdsecTier0Object {
                [pscustomobject]@{ Sid = "$script:DomainSid-1500"; Name = 'admin1'; DistinguishedName = 'CN=admin1,OU=Admins,OU=Corp,DC=lab,DC=test'; ObjectClass = 'user' }
                [pscustomobject]@{ Sid = "$script:DomainSid-1000"; Name = 'DC01$'; DistinguishedName = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test'; ObjectClass = 'computer' }
                [pscustomobject]@{ Sid = "$script:DomainSid-500"; Name = 'Administrator'; DistinguishedName = 'CN=Administrator,CN=Users,DC=lab,DC=test'; ObjectClass = 'user' }
            }
            # Parsed before the mock is set up: a mock that calls the command it mocks does not reach the real one
            # on every Pester version.
            $script:Sds = @{
                'OU=Admins,OU=Corp,DC=lab,DC=test' = Get-AdsecSecurityDescriptor -Bytes (New-TestSd)
                'OU=Corp,DC=lab,DC=test'           = Get-AdsecSecurityDescriptor -Bytes (New-TestSd -Aces @(@{ Sid = "$script:DomainSid-3300"; Mask = 0x20; ObjectType = [guid]'f30e3bbe-9ff0-11d1-b603-0000f80367c1' }, @{ Sid = "$script:DomainSid-3400"; Mask = 0x100 }))
            }
            Mock Get-AdsecSecurityDescriptor -ParameterFilter { $DistinguishedName } { if ($script:Sds.ContainsKey($DistinguishedName)) { $script:Sds[$DistinguishedName] } }
        }

        It 'lists gPLink writers on the OUs above Tier 0 objects, not the Domain Controllers OU or containers' {
            Test-MtAdsecTier0OuGpoLink | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 permission' -and $text -match "OU=Corp,DC=lab,DC=test \| admin1 \| name-of-$script:DomainSid-3300 \| WriteProperty \(gPLink\)" -and $text -notmatch '3400' }
        }

        It 'passes as not applicable when Tier 0 objects sit only in containers and the Domain Controllers OU' {
            Mock Get-AdsecTier0Object { [pscustomobject]@{ Sid = "$script:DomainSid-500"; Name = 'Administrator'; DistinguishedName = 'CN=Administrator,CN=Users,DC=lab,DC=test'; ObjectClass = 'user' } }
            Test-MtAdsecTier0OuGpoLink | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'No Tier 0 object sits in an OU' }
        }

        It 'is Investigate when no OU can be read' {
            $script:Sds = @{}
            Test-MtAdsecTier0OuGpoLink | Should -BeNullOrEmpty
        }
    }

    Context '4026 SYSVOL replication settings' {
        BeforeEach {
            Mock Get-AdsecDomainController { New-TestDc 'dc01' }
            $script:Subscription = New-TestSd -Aces @(@{ Sid = "$script:DomainSid-3500"; Mask = 0x40000000 })
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Domain System Volume,CN=DFSR-GlobalSettings*' } {
                New-TestEntry $BaseDN @{ name = 'Domain System Volume'; nTSecurityDescriptor = (New-TestSd) }
                New-TestEntry "CN=SYSVOL Share,$BaseDN" @{ name = 'SYSVOL Share'; nTSecurityDescriptor = (New-TestSd) }
            }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Domain System Volume,CN=DFSR-LocalSettings*' } { New-TestEntry "CN=SYSVOL Subscription,$BaseDN" @{ name = 'SYSVOL Subscription'; nTSecurityDescriptor = $script:Subscription } }
        }

        It 'lists principals outside Tier 0 that can change a domain controller''s SYSVOL subscription' {
            Test-MtAdsecSysvolReplicationControl | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 principal' -and $text -match "name-of-$script:DomainSid-3500 \| 1 \| SYSVOL Subscription \(dc01\) \| WriteProperty \(all properties\)" }
        }

        It 'passes when only Tier 0 principals can change them' {
            $script:Subscription = New-TestSd
            Test-MtAdsecSysvolReplicationControl | Should -BeTrue
        }

        It 'passes as not applicable when SYSVOL is replicated by FRS' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Domain System Volume,CN=DFSR-GlobalSettings*' } { }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like '*File Replication Service*' } { New-TestEntry $BaseDN @{ name = 'Domain System Volume (SYSVOL share)' } }
            Test-MtAdsecSysvolReplicationControl | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'replicated by FRS' }
        }

        It 'is Investigate when the replication group cannot be read' {
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like 'CN=Domain System Volume,CN=DFSR-GlobalSettings*' } { throw 'Access denied' }
            Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -like '*File Replication Service*' } { }
            Test-MtAdsecSysvolReplicationControl | Should -BeNullOrEmpty
        }
    }
}
