BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'AD CS: 5001, 5002, 5003, 5004, 5005, 5006, 5007, 5008, 5010, 5011' -Skip:(-not $IsWindows) {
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

    BeforeEach {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecSchemaGuidMap { $null }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Invoke-AdsecLdapSearch { }
    }

    It '5001 fails for an ESC1 template open to Domain Users' {
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Esc1' -NameFlag '1') }
        Test-MtAdsecAdcsEsc1 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "\| Esc1 display \| Client Authentication \| Lab CA \| name-of-$script:DomainUsers \|" }
    }

    It '5001 passes when only Tier 0 can enroll, when approval is needed, or when the template is not published' {
        Mock Get-AdsecPkiState {
            New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Admins' -NameFlag '1' -Enroll @($script:Da)), (New-TestTemplateEntry -Name 'Approved' -NameFlag '1' -EnrollmentFlag '2') `
                -Unpublished (New-TestTemplateEntry -Name 'Spare' -NameFlag '1')
        }
        Test-MtAdsecAdcsEsc1 | Should -BeTrue
    }

    It 'AD CS checks pass without an enterprise CA and investigate when AD CS cannot be read' {
        Mock Get-AdsecPkiState { New-TestPkiState -NoCa }
        Test-MtAdsecAdcsEsc1 | Should -BeTrue
        Test-MtAdsecAdcsEsc4 | Should -BeTrue
        Test-MtAdsecAdcsCaCertificateStrength | Should -BeTrue
        Mock Get-AdsecPkiState { [pscustomobject]@{ Readable = $false } }
        Test-MtAdsecAdcsEsc1 | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '5002 fails for an any-purpose template' {
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Any' -Eku @($script:Oid.Any)) }
        Test-MtAdsecAdcsEsc2 | Should -BeFalse
    }

    It '5003 fails for an open agent template when a schema 1 authentication template accepts agents, and passes otherwise' {
        $agent = New-TestTemplateEntry -Name 'Agent' -Eku @($script:Oid.Agent)
        Mock Get-AdsecPkiState { New-TestPkiState -Entry $agent, (New-TestTemplateEntry -Name 'User' -Version 1) }
        Test-MtAdsecAdcsEsc3 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| Agent display \| User display \|' }
        Mock Get-AdsecPkiState { New-TestPkiState -Entry $agent }
        Test-MtAdsecAdcsEsc3 | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'no published authentication template accepts' }
    }

    It '5004 reports write access to a published template, and only notes it on an unpublished one' {
        Mock Get-AdsecSchemaGuidMap {
            [pscustomobject]@{ ByName = @{ 'msPKI-Certificate-Name-Flag' = $script:NameFlagGuid }; ByGuid = @{ $script:NameFlagGuid.ToString() = [pscustomobject]@{ Name = 'msPKI-Certificate-Name-Flag'; Kind = 'Attribute'; PropertySet = $null } } }
        }
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Web' -Writer $script:Helpdesk) -Unpublished (New-TestTemplateEntry -Name 'Old' -Owner $script:Helpdesk) }
        Test-MtAdsecAdcsEsc4 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match "\| Web display \| name-of-$script:Helpdesk \| WriteProperty \(msPKI-Certificate-Name-Flag\) \|" -and $text -match '1 permission\(s\) of the same kind are on unpublished' }
    }

    It '5005 reports create rights on the Certificate Templates container but not those of the CA computer' {
        $bytes = ConvertTo-TestSecurityDescriptorBytes -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x1; Add-TestObjectAce -Acl $a -Sid "$script:DomainSid-1500" -Mask 0xF01FF; , $a })
        Mock Get-AdsecPkiState { New-TestPkiState }
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $BaseDN -eq $script:Base } {
            [pscustomobject]@{ DistinguishedName = "CN=Certificate Templates,$script:Base"; cn = 'Certificate Templates'; objectClass = @('top', 'container'); nTSecurityDescriptor = $bytes }
        }
        Test-MtAdsecAdcsEsc5 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match "\| Certificate Templates \| container \| name-of-$script:Helpdesk \| CreateChild \(all classes\) \|" -and $text -notmatch '-1500' }
    }

    It '5006 fails for an authentication template without the security extension' {
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'NoExt' -EnrollmentFlag '524288') }
        Test-MtAdsecAdcsEsc9 | Should -BeFalse
    }

    It '5007 fails for a template whose issuance policy is linked to a group' {
        $policy = [pscustomobject]@{ Name = 'High assurance'; Oid = '1.3.6.1.4.1.311.21.8.1.2.3'; Group = 'CN=Tier1 Admins,OU=Groups,DC=lab,DC=test' }
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Linked' -Policy @('1.3.6.1.4.1.311.21.8.1.2.3')) -Policies $policy }
        Test-MtAdsecAdcsEsc13 | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| High assurance \| Tier1 Admins \|' }
    }

    It '5008 fails for a schema 1 template that lets Domain Users supply the subject, and 5009 lists it too' {
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'WebV1' -Version 1 -NameFlag '1' -Eku @($script:Oid.Server)) }
        Test-MtAdsecAdcsEsc15 | Should -BeFalse
        Test-MtAdsecAdcsSuppliedSubject | Should -BeFalse
        Test-MtAdsecAdcsEsc1 | Should -BeTrue
    }

    It '5010 flags a published RSA template that allows 1024-bit keys' {
        Mock Get-AdsecPkiState { New-TestPkiState -Entry (New-TestTemplateEntry -Name 'Short' -MinKey 1024), (New-TestTemplateEntry -Name 'Long') }
        Test-MtAdsecAdcsTemplateKeySize | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| Short display \| 1024 bits \|' -and $Result -notmatch 'Long display' }
    }

    It '5011 flags a weak certificate in the NTAuth store' {
        $weak = New-TestCertificate -KeySize 1024 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)
        $strong = New-TestCertificate -KeySize 2048 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)
        Mock Get-AdsecPkiState { New-TestPkiState -Certificates @(, $strong) -NtAuth @(, $weak) }
        Test-MtAdsecAdcsCaCertificateStrength | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| CN=Lab Root \| NTAuth store \| RSA 1024-bit key' -and $Result -notmatch 'Enterprise CA Lab CA' }
    }
}

Describe 'AD CS: 5017, 5012, 5013, 5014, 5015, 5016' -Skip:(-not $IsWindows) {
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
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        $script:Cas = @(New-TestCa)
        Mock Get-AdsecPkiState { [pscustomobject]@{ Readable = $true; Cas = $script:Cas; Templates = @() } }
        $script:Configuration = New-TestCaConfiguration
        Mock Get-AdsecCaConfiguration { $script:Configuration }
    }

    Context 'ADSEC.5017 chase to a client-named DC (CVE-2026-54121)' {
        BeforeEach {
            $script:Build = @{ CurrentBuildNumber = '17763'; UBR = 5936 }
            Mock Get-AdsecRemoteRegistryValue {
                if ($script:Build.ContainsKey($ValueName) -and $null -ne $script:Build[$ValueName]) { [pscustomobject]@{ Status = 'Read'; Value = $script:Build[$ValueName]; Error = $null } }
                else { [pscustomobject]@{ Status = 'Denied'; Value = $null; Error = 'Access is denied.' } }
            }
        }

        It 'fails for the default flags on a build older than the fix' {
            Test-MtAdsecCaClientDcChase | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'LAB-CA' -and $text -match '17763\.5936' -and $text -match 'KB5099538 or later \(Windows Server 2019, build 17763\.9020\)' }
        }

        It 'passes, with a note, when the flag is on but the update is installed' {
            $script:Build = @{ CurrentBuildNumber = '26100'; UBR = 33158 }
            Test-MtAdsecCaClientDcChase | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'July 2026 update installed' -and $Result -match 'LAB-CA \(26100\.33158\)' }
        }

        It 'passes without reading the build when the flag is off' {
            $script:Configuration = New-TestCaConfiguration -EditFlags (0x11014E -band -bnot 0x100000)
            Test-MtAdsecCaClientDcChase | Should -BeTrue
            Should -Invoke Get-AdsecRemoteRegistryValue -Times 0
        }

        It 'lists a Windows version too old to have an update' {
            $script:Build = @{ CurrentBuildNumber = '7601'; UBR = 24000 }
            Test-MtAdsecCaClientDcChase | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'no update exists' }
        }

        It 'reports Investigate for an unknown build or one that cannot be read' {
            $script:Build = @{ CurrentBuildNumber = '26300'; UBR = 100 }
            Test-MtAdsecCaClientDcChase | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'not one this check knows' }
            $script:Build = @{ CurrentBuildNumber = '17763'; UBR = $null }
            Test-MtAdsecCaClientDcChase | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'build could not be read' }
        }
    }

    It '5012 fails with EDITF_ATTRIBUTESUBJECTALTNAME2 on, and passes without it' {
        $script:Configuration = New-TestCaConfiguration -EditFlags (0x11014E -bor 0x40000)
        Test-MtAdsecCaSubjectAltNameFlag | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'LAB-CA' -and $text -match 'EDITF_ATTRIBUTESUBJECTALTNAME2' }
        $script:Configuration = New-TestCaConfiguration
        Test-MtAdsecCaSubjectAltNameFlag | Should -BeTrue
    }

    It '5012 passes when there is no enterprise CA' {
        $script:Cas = @()
        Test-MtAdsecCaSubjectAltNameFlag | Should -BeTrue
        Should -Invoke Get-AdsecCaConfiguration -Times 0 -Exactly
    }

    It '5012 reports Investigate when the CA server cannot be read' {
        $script:Configuration = New-TestCaConfiguration -Status 'Unreachable'
        Test-MtAdsecCaSubjectAltNameFlag | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match '1 CA\(s\) could not be checked' -and $Result -match 'RPC server is unavailable' }
    }

    It '5013 lists Manage CA and Manage Certificates outside Tier 0, not enroll rights or Tier 0' {
        $script:Configuration = New-TestCaConfiguration -Security (New-TestCaSecurity @{
                'S-1-5-32-544' = 3; "$script:DomainSid-512" = 3; "$script:DomainSid-1105" = 2; "$script:DomainSid-1106" = 1; 'S-1-5-11' = 768
            })
        Test-MtAdsecCaManagementPermissions | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $Result -match '2 principal' -and $Result -match "name-of-$script:DomainSid-1105 \| Manage certificates" -and $Result -match "name-of-$script:DomainSid-1106 \| Manage CA" -and $Result -notmatch 'S-1-5-11'
        }
    }

    It '5013 passes with default permissions' {
        $script:Configuration = New-TestCaConfiguration -Security (New-TestCaSecurity @{ 'S-1-5-32-544' = 3; "$script:DomainSid-512" = 3; "$script:DomainSid-519" = 3; 'S-1-5-11' = 768 })
        Test-MtAdsecCaManagementPermissions | Should -BeTrue
    }

    Context '5014 web enrollment' {
        BeforeEach {
            $script:Urls = @()
            Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ cn = 'LAB-CA'; 'msPKI-Enrollment-Servers' = $script:Urls } }
            $script:Web = [pscustomobject]@{ Status = 'Read'; Error = $null; Installed = $false; RequireSsl = $false; WindowsAuthentication = $false; ExtendedProtection = 'None' }
            Mock Get-AdsecWebEnrollmentState { $script:Web }
        }

        It 'fails for web enrollment over HTTP without extended protection' {
            $script:Web.Installed = $true
            Test-MtAdsecCaWebEnrollmentRelay | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'ca01\.lab\.test/certsrv' -and $Result -match 'Accepts HTTP' -and $Result -match 'Extended protection is None' }
        }

        It 'fails for an enrollment web service published over HTTP' {
            $script:Urls = @("1`n4`n0`nhttp://ces.lab.test/LAB-CA_CES_Kerberos/service.svc/CES`n0", "1`n2`n0`nhttps://ces.lab.test/x/service.svc/CES`n0")
            Test-MtAdsecCaWebEnrollmentRelay | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 AD CS web endpoint' -and $text -match 'http://ces\.lab\.test' -and $text -notmatch 'https://ces' }
        }

        It 'passes when web enrollment requires HTTPS and extended protection, or is not installed' {
            Test-MtAdsecCaWebEnrollmentRelay | Should -BeTrue
            $script:Web.Installed = $true; $script:Web.RequireSsl = $true; $script:Web.ExtendedProtection = 'Require'
            Test-MtAdsecCaWebEnrollmentRelay | Should -BeTrue
        }

        It 'reports Investigate when the CA server''s files cannot be read' {
            $script:Web = [pscustomobject]@{ Status = 'Unreachable'; Error = 'Access is denied.'; Installed = $false; RequireSsl = $false; WindowsAuthentication = $false; ExtendedProtection = 'None' }
            Test-MtAdsecCaWebEnrollmentRelay | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Access is denied' }
        }
    }

    It '5015 fails without IF_ENFORCEENCRYPTICERTREQUEST and passes with it' {
        $script:Configuration = New-TestCaConfiguration -InterfaceFlags 0x41
        Test-MtAdsecCaRpcEncryption | Should -BeFalse
        $script:Configuration = New-TestCaConfiguration -InterfaceFlags 0x641
        Test-MtAdsecCaRpcEncryption | Should -BeTrue
    }

    It '5016 fails when the security extension is disabled, and passes otherwise' {
        $script:Configuration = New-TestCaConfiguration -Disabled @('1.3.6.1.4.1.311.25.2')
        Test-MtAdsecCaSecurityExtensionDisabled | Should -BeFalse
        $script:Configuration = New-TestCaConfiguration -Disabled @('1.3.6.1.4.1.311.21.7')
        Test-MtAdsecCaSecurityExtensionDisabled | Should -BeTrue
    }

    It '5016 passes when the only CA found is excluded' {
        $script:Configuration = New-TestCaConfiguration -Disabled @('1.3.6.1.4.1.311.25.2')
        Mock Get-MtSetting { @{ 'ADSEC.5016' = @('LAB-CA') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        Test-MtAdsecCaSecurityExtensionDisabled | Should -BeTrue
    }
}

Describe 'AD CS: 5011' -Skip:(-not $IsWindows) {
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

    Context '5011 certificate weaknesses' {
        BeforeAll {
            function New-TestCertificateBytes([int] $Bits, [System.Security.Cryptography.HashAlgorithmName] $Hash) {
                $key = [System.Security.Cryptography.RSA]::Create($Bits)
                $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=Test CA', $key, $Hash, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
                $certificate = $request.CreateSelfSigned([datetimeoffset]::UtcNow.AddDays(-1), [datetimeoffset]::UtcNow.AddYears(1))
                , $certificate.RawData
            }
        }

        It 'detects the ROCA fingerprint but not an ordinary modulus' {
            $roca = [System.Numerics.BigInteger]::Pow(65537, 40).ToByteArray()
            [array]::Reverse($roca)
            Test-AdsecRocaModulus -Modulus $roca | Should -BeTrue
            $ordinary = [System.Security.Cryptography.RSA]::Create(2048).ExportParameters($false).Modulus
            Test-AdsecRocaModulus -Modulus $ordinary | Should -BeFalse
        }

        It 'reports small keys, and nothing for a strong certificate' {
            Get-AdsecCertificateWeakness -Bytes (New-TestCertificateBytes -Bits 1024 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)) | Should -Be 'RSA 1024-bit key'
            Get-AdsecCertificateWeakness -Bytes (New-TestCertificateBytes -Bits 2048 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)) | Should -BeNullOrEmpty
        }

        It 'reads the certificate out of a Group Policy certificate blob' {
            $der = New-TestCertificateBytes -Bits 2048 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)
            $blob = [byte[]](@([BitConverter]::GetBytes([uint32]3) + [BitConverter]::GetBytes([uint32]1) + [BitConverter]::GetBytes([uint32]4) + [byte[]](1, 2, 3, 4) +
                    [BitConverter]::GetBytes([uint32]32) + [BitConverter]::GetBytes([uint32]1) + [BitConverter]::GetBytes([uint32]$der.Length) + $der))
            (ConvertFrom-AdsecCertificateBlob -Blob $blob).Length | Should -Be $der.Length
        }

        It 'lists a weak certificate deployed by a GPO and names unreadable GPOs' {
            $der = New-TestCertificateBytes -Bits 1024 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)
            $script:Blob = [byte[]](@([BitConverter]::GetBytes([uint32]32) + [BitConverter]::GetBytes([uint32]1) + [BitConverter]::GetBytes([uint32]$der.Length) + $der))
            Mock Get-AdsecPkiState { [pscustomobject]@{ Readable = $true; Cas = @(); NtAuthCertificates = @() } }
            Mock Get-AdsecSysvolPolicy {
                [pscustomobject]@{ DisplayName = 'Trust Root'; Readable = $true; FileSysPath = 'x' }
                [pscustomobject]@{ DisplayName = 'Locked'; Readable = $false; FileSysPath = 'y' }
            }
            Mock Read-AdsecGpoFile { [pscustomobject]@{ Key = 'Software\Policies\Microsoft\SystemCertificates\Root\Certificates\ABCDEF'; ValueName = 'Blob'; Type = 3; Value = $script:Blob } }
            Test-MtAdsecAdcsCaCertificateStrength | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'GPO Trust Root \(Root store\)' -and $text -match 'RSA 1024-bit key' -and $text -match 'could not be read.*Locked' }
        }

        It 'leaves out GPO certificates outside the root and intermediate CA stores' {
            $der = New-TestCertificateBytes -Bits 1024 -Hash ([System.Security.Cryptography.HashAlgorithmName]::SHA256)
            $script:Blob = [byte[]](@([BitConverter]::GetBytes([uint32]32) + [BitConverter]::GetBytes([uint32]1) + [BitConverter]::GetBytes([uint32]$der.Length) + $der))
            Mock Get-AdsecPkiState { [pscustomobject]@{ Readable = $true; Cas = @(); NtAuthCertificates = @() } }
            Mock Get-AdsecSysvolPolicy { [pscustomobject]@{ DisplayName = 'Default Domain Policy'; Readable = $true; FileSysPath = 'x' } }
            Mock Read-AdsecGpoFile {
                [pscustomobject]@{ Key = 'Software\Policies\Microsoft\SystemCertificates\EFS\Certificates\ABCDEF'; ValueName = 'Blob'; Type = 3; Value = $script:Blob }
                [pscustomobject]@{ Key = 'Software\Policies\Microsoft\SystemCertificates\Disallowed\Certificates\FEDCBA'; ValueName = 'Blob'; Type = 3; Value = $script:Blob }
            }
            Test-MtAdsecAdcsCaCertificateStrength | Should -Not -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -notmatch 'EFS store' -and $Result -notmatch 'Disallowed store' }
        }
    }
}

Describe 'AD CS: 5018' -Skip:(-not $IsWindows) {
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

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        $script:Cas = @(New-TestCa)
        Mock Get-AdsecPkiState { [pscustomobject]@{ Readable = $true; Cas = $script:Cas; Templates = @() } }
        $script:Configuration = New-TestCaConfiguration
        Mock Get-AdsecCaConfiguration { $script:Configuration }
    }

    Context '5018 CA audit filter' {
        It 'passes when every category is audited' {
            Test-MtAdsecCaAuditFilter | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'AuditFilter 127' }
        }

        It 'fails when the filter is not set, listing every category' {
            $script:Configuration = New-TestCaConfiguration -AuditFilter $null
            Test-MtAdsecCaAuditFilter | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'LAB-CA \| ca01\.lab\.test \| Not set \(0\) \| Start and stop the CA service; .*Change CA configuration' }
        }

        It 'names only the categories left out' {
            $script:Configuration = New-TestCaConfiguration -AuditFilter 123
            Test-MtAdsecCaAuditFilter | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| 123 \| Issue and manage certificate requests \|' }
        }

        It 'passes as not applicable without an enterprise CA' {
            $script:Cas = @()
            Test-MtAdsecCaAuditFilter | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'No enterprise certification authority' }
        }

        It 'is Investigate when the only CA cannot be read' {
            $script:Configuration = New-TestCaConfiguration -Status 'Unreachable'
            Test-MtAdsecCaAuditFilter | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'RPC server is unavailable' }
        }

        It 'can exclude a CA' {
            $script:Configuration = New-TestCaConfiguration -AuditFilter 0
            Mock Get-MtSetting { @{ 'ADSEC.5018' = @('LAB-CA') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
            Test-MtAdsecCaAuditFilter | Should -BeTrue
        }
    }
}
