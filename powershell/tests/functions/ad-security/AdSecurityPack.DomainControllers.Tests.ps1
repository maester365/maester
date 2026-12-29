BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Domain controllers and protocols: 7014, 7015, 7016, 7017' -Skip:(-not $IsWindows) {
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
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        $script:Controllers = @((New-TestDc 'dc01'), (New-TestDc 'dc02'))
        Mock Get-AdsecDomainController { $script:Controllers }
        $script:Registry = @{}
        Mock Get-AdsecRemoteRegistryValue {
            $key = "$ComputerName|$ValueName"
            if ($script:Registry.ContainsKey($key)) { $script:Registry[$key] } else { [pscustomobject]@{ Status = 'NotSet'; Value = $null; Error = $null } }
        }
        function Set-TestRegistry([string] $Computer, [string] $Name, $Value, [string] $Status = 'Read') {
            $script:Registry["$Computer|$Name"] = [pscustomobject]@{ Status = $Status; Value = $Value; Error = if ($Status -ne 'Read') { 'WinRM: refused DCOM: refused' } else { $null } }
        }
    }

    It '7014 fails for a domain controller whose spooler runs, even when its pipe is absent' {
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = 'Read'; State = if ($ComputerName -like 'dc01*') { 'Running' } else { 'Stopped' }; StartMode = 'Auto'; Error = $null } }
        Mock Test-AdsecNamedPipe { [pscustomobject]@{ Status = 'Absent'; Error = $null } }
        Test-MtAdsecDcSpoolerService | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'dc01\.lab\.test \| No \| Running \(start mode Auto\)' -and $text -notmatch 'dc02' }
        Should -Invoke Test-AdsecNamedPipe -Times 0
    }

    It '7014 falls back to the pipe when the service state cannot be read' {
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = 'Unreachable'; State = $null; StartMode = $null; Error = 'WinRM: refused DCOM: refused' } }
        Mock Test-AdsecNamedPipe { [pscustomobject]@{ Status = if ($ComputerName -like 'dc01*') { 'Open' } else { 'Absent' }; Error = $null } }
        Test-MtAdsecDcSpoolerService | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc01\.lab\.test \| No \| Answers on' -and $Result -match 'dc02\.lab\.test: the service state could not be read \(WinRM: refused' }
    }

    It '7014 reports Investigate, not a pass, when no state can be read and no pipe answers' {
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = 'Unreachable'; State = $null; StartMode = $null; Error = 'Access is denied.' } }
        Mock Test-AdsecNamedPipe { [pscustomobject]@{ Status = 'Absent'; Error = $null } }
        Test-MtAdsecDcSpoolerService | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '7014 passes when the spooler is stopped or not installed' {
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = if ($ComputerName -like 'dc01*') { 'Read' } else { 'NotInstalled' }; State = 'Stopped'; StartMode = 'Disabled'; Error = $null } }
        Test-MtAdsecDcSpoolerService | Should -BeTrue
    }

    It '7015 fails before Windows Server 2025 unless LDAPServerIntegrity is 2' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'LDAPServerIntegrity' -Value 1
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'CurrentBuildNumber' -Value '20348'
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'CurrentBuildNumber' -Value '17763'
        Test-MtAdsecDcLdapSigning | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '2 domain controller' -and $text -match 'dc01\.lab\.test \| 20348 \| 1 \(negotiated, not required\)' -and $text -match 'dc02\.lab\.test \| 17763 \| Not set' }
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'LDAPServerIntegrity' -Value 2
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LDAPServerIntegrity' -Value 2
        Test-MtAdsecDcLdapSigning | Should -BeTrue
    }

    It '7015 passes Windows Server 2025 on its default enforcement, and says so' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'LDAPServerIntegrity' -Value 1
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'CurrentBuildNumber' -Value '26100'
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LDAPServerIntegrity' -Value 2
        Test-MtAdsecDcLdapSigning | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'rely on its default enforcement' -and $Result -match 'dc01\.lab\.test' -and $Result -notmatch 'dc02\.lab\.test' }
    }

    It '7015 reports Investigate when the registry or the Windows build cannot be read and nothing else is found' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'LDAPServerIntegrity' -Value 2
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LDAPServerIntegrity' -Value 1
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'CurrentBuildNumber' -Value $null -Status 'Unreachable'
        Test-MtAdsecDcLdapSigning | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'dc02\.lab\.test: its Windows build could not be read' }
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LDAPServerIntegrity' -Value $null -Status 'Unreachable'
        Test-MtAdsecDcLdapSigning | Should -BeNullOrEmpty
    }

    It '7016 fails unless channel binding is always required' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'LdapEnforceChannelBinding' -Value 1
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LdapEnforceChannelBinding' -Value 2
        Test-MtAdsecDcChannelBindingRequired | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 domain controller' -and $Result -match 'when the client supports it' -and $Result -notmatch 'dc02' }
    }

    It '7017 lists an allow list with the accounts it exempts, and enforcement turned off' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'VulnerableChannelAllowList' -Value "O:BAG:BAD:(A;;RC;;;$script:DomainSid-1500)"
        Set-TestRegistry -Computer 'dc02.lab.test' -Name 'FullSecureChannelProtection' -Value 0
        Test-MtAdsecDcNetlogonSecureChannel | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 setting' -and $Result -match "name-of-$script:DomainSid-1500" -and $Result -match 'FullSecureChannelProtection = 0' }
    }

    It '7017 passes with neither value set, or enforcement on' {
        Set-TestRegistry -Computer 'dc01.lab.test' -Name 'FullSecureChannelProtection' -Value 1
        Test-MtAdsecDcNetlogonSecureChannel | Should -BeTrue
    }

    Context 'DNS zones' {
        BeforeEach {
            $script:Zones = @{
                'dc01.lab.test' = [pscustomobject]@{ Status = 'Read'; Error = $null; Zones = @(
                        [pscustomobject]@{ Name = 'lab.test'; ZoneType = 1; DsIntegrated = $true; AllowUpdate = 1; SecureSecondaries = 0; AutoCreated = $false; Reverse = $false }
                        [pscustomobject]@{ Name = 'TrustAnchors'; ZoneType = 1; DsIntegrated = $true; AllowUpdate = 1; SecureSecondaries = 0; AutoCreated = $false; Reverse = $false }
                        [pscustomobject]@{ Name = '0.in-addr.arpa'; ZoneType = 1; DsIntegrated = $false; AllowUpdate = 1; SecureSecondaries = 0; AutoCreated = $true; Reverse = $true }
                        [pscustomobject]@{ Name = 'branch.test'; ZoneType = 1; DsIntegrated = $false; AllowUpdate = 2; SecureSecondaries = 3; AutoCreated = $false; Reverse = $false }
                    ) }
                'dc02.lab.test' = [pscustomobject]@{ Status = 'Read'; Error = $null; Zones = @(
                        [pscustomobject]@{ Name = 'lab.test'; ZoneType = 1; DsIntegrated = $true; AllowUpdate = 1; SecureSecondaries = 0; AutoCreated = $false; Reverse = $false }
                    ) }
            }
            Mock Get-AdsecDnsServerZone { $script:Zones[$ComputerName] }
        }

        It '7018 lists an AD-integrated zone open to transfers once, with both servers, and skips built-in zones' {
            Test-MtAdsecDnsZoneTransfer | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '1 DNS zone' -and $Result -match 'lab\.test \| Yes \| dc01\.lab\.test, dc02\.lab\.test' -and $Result -notmatch 'TrustAnchors' -and $Result -notmatch 'in-addr' -and $Result -notmatch 'branch'
            }
        }

        It '7019 lists a zone with nonsecure updates' {
            Test-MtAdsecDnsInsecureUpdate | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 DNS zone' -and $Result -match 'Nonsecure and secure' }
        }

        It 'skips domain controllers that do not run DNS, and passes when the rest are secure' {
            $script:Zones['dc01.lab.test'].Zones = @($script:Zones['dc01.lab.test'].Zones | Where-Object Name -EQ 'branch.test')
            $script:Zones['dc02.lab.test'] = [pscustomobject]@{ Status = 'NotDnsServer'; Error = 'Invalid namespace'; Zones = @() }
            Test-MtAdsecDnsZoneTransfer | Should -BeTrue
            Test-MtAdsecDnsInsecureUpdate | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'on the 1 domain controller' }
        }
    }
}

Describe 'Domain controllers and protocols: 7020' -Skip:(-not $IsWindows) {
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

    It '7020 lists a query policy with an IP deny list, decoding address and mask' {
        Mock Get-AdsecObjectByDn { [pscustomobject]@{ cn = 'Query-Policies' } }
        Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=Default Query Policy,CN=Query-Policies,CN=Directory Service,CN=Windows NT,CN=Services,CN=Configuration,DC=lab,DC=test'; name = 'Default Query Policy'; lDAPIPDenyList = @(, [byte[]](192, 0, 2, 1, 255, 255, 255, 255)) } }
        Test-MtAdsecLdapIpDenyList | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'Default Query Policy \| 192\.0\.2\.1 \(mask 255\.255\.255\.255\) \| 1' }
        # As the search returns it: a single value is one byte array.
        Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=P2,CN=Query-Policies,CN=Directory Service,CN=Windows NT,CN=Services,CN=Configuration,DC=lab,DC=test'; name = 'P2'; lDAPIPDenyList = [byte[]](10, 1, 2, 3, 255, 255, 255, 0) } }
        Test-MtAdsecLdapIpDenyList | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'P2 \| 10\.1\.2\.3 \(mask 255\.255\.255\.0\) \| 1' }
    }
}

Describe 'Domain controllers and protocols: 7021, 7022, 7023' -Skip:(-not $IsWindows) {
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

    Context '7021 backup age' {
        BeforeEach {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ DistinguishedName = $DistinguishedName } }
        }

        It 'passes when every naming context was backed up recently' {
            Mock Get-AdsecAttributeMetadata { @{ dsasignature = [pscustomobject]@{ Changed = [datetime]::UtcNow.AddDays(-1) } } }
            Test-MtAdsecBackupAge | Should -BeTrue
        }

        It 'lists contexts never backed up or backed up too long ago, and notes unreadable ones' {
            Mock Get-AdsecAttributeMetadata {
                switch -Wildcard ($DistinguishedName) {
                    'DC=lab,DC=test' { @{ dsasignature = [pscustomobject]@{ Changed = [datetime]::UtcNow.AddDays(-30) } } }
                    'CN=Configuration,*' { @{ whencreated = [pscustomobject]@{ Changed = [datetime]::UtcNow } } }
                    'CN=Schema,*' { @{ dsasignature = [pscustomobject]@{ Changed = [datetime]::UtcNow.AddDays(-2) } } }
                    default { $null }
                }
            }
            Test-MtAdsecBackupAge | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '2 naming context' -and $Result -match '\| Domain \| \d{4}-\d\d-\d\d \| 30 \|' -and $Result -match '\| Configuration \| Never \|' -and
                $Result -notmatch '\| Schema \|' -and $Result -match 'DomainDnsZones, ForestDnsZones could not be read'
            }
        }

        It 'counts a later backup interval from ADSEC.BackupDays' {
            Mock Get-MtSetting { if ($Name -eq 'ADSEC.BackupDays') { 60 } else { $Default } }
            Mock Get-AdsecAttributeMetadata { @{ dsasignature = [pscustomobject]@{ Changed = [datetime]::UtcNow.AddDays(-30) } } }
            Test-MtAdsecBackupAge | Should -BeTrue
        }

        It 'is Investigate when no metadata can be read' {
            Mock Get-AdsecAttributeMetadata { $null }
            Test-MtAdsecBackupAge | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
        }
    }

    Context '7022 domain password policy' {
        BeforeEach {
            $script:Policy = [ordered]@{
                minPwdLength = '15'; pwdHistoryLength = '24'; minPwdAge = (Get-TestInterval 1440); maxPwdAge = '-9223372036854775808'; pwdProperties = '1'
                lockoutThreshold = '5'; lockoutDuration = (Get-TestInterval 15); lockOutObservationWindow = (Get-TestInterval 15)
            }
            Mock Get-AdsecObjectByDn { [pscustomobject]$script:Policy }
        }

        It 'passes a policy that follows guidance, and reports the maximum age only' {
            Test-MtAdsecDomainPasswordPolicy | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Passwords never expire' -and $Result -match 'reported only' }
        }

        It 'lists each weak setting' {
            $script:Policy.minPwdLength = '7'; $script:Policy.pwdHistoryLength = '10'; $script:Policy.minPwdAge = '0'; $script:Policy.pwdProperties = '17'
            $script:Policy.lockoutThreshold = '10'; $script:Policy.lockoutDuration = (Get-TestInterval 5); $script:Policy.lockOutObservationWindow = (Get-TestInterval 5)
            Test-MtAdsecDomainPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '7 setting' -and $Result -match 'Minimum password length \| 7 characters' -and $Result -match 'Enforce password history \| 10 passwords' -and
                $Result -match 'Minimum password age \| 0 days' -and $Result -match 'reversible encryption \| Enabled' -and $Result -match 'lockout threshold \| 10 failed attempts' -and
                $Result -match 'lockout duration \| 5 minutes' -and $Result -match 'lockout counter after \| 5 minutes'
            }
        }

        It 'flags lockout off without judging its duration, and accepts locked until unlocked' {
            $script:Policy.lockoutThreshold = '0'; $script:Policy.lockoutDuration = (Get-TestInterval 1)
            Test-MtAdsecDomainPasswordPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 setting' -and $text -match 'Off \(0\)' -and $text -notmatch 'lockout duration \|' }
            $script:Policy.lockoutThreshold = '3'; $script:Policy.lockoutDuration = '-9223372036854775808'
            Test-MtAdsecDomainPasswordPolicy | Should -BeTrue
        }

        It 'does not flag complexity off' {
            $script:Policy.pwdProperties = '0'
            Test-MtAdsecDomainPasswordPolicy | Should -BeTrue
        }

        It 'is Investigate when the policy cannot be read' {
            Mock Get-AdsecObjectByDn { $null }
            Test-MtAdsecDomainPasswordPolicy | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
        }
    }

    Context '7023 tombstone lifetime' {
        It 'passes at 180 days' {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ tombstoneLifetime = '180' } }
            Test-MtAdsecTombstoneLifetime | Should -BeTrue
        }

        It 'fails when not set, counting it as 60 days' {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ tombstoneLifetime = $null } }
            Test-MtAdsecTombstoneLifetime | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'is 60 days' -and $text -match 'Not set \(60 days\)' }
        }

        It 'is Investigate when the object cannot be read' {
            Mock Get-AdsecObjectByDn { $null }
            Test-MtAdsecTombstoneLifetime | Should -BeNullOrEmpty
        }
    }
}

Describe 'Domain controllers and protocols: 7024, 7025, 7027, 7028, 7029, 7030, 7031' -Skip:(-not $IsWindows) {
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

    Context '7024 LDAP authorization heuristics' {
        It 'passes with ANSSI''s suggested value and adds no note' {
            Mock Get-AdsecDsHeuristic { '0000000001000000000200000001130' }
            Test-MtAdsecLdapAuthorizationHeuristics | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -notmatch 'not set to 1' }
        }

        It 'passes an empty value but notes that 28 and 29 are not set to 1' {
            Mock Get-AdsecDsHeuristic { '' }
            Test-MtAdsecLdapAuthorizationHeuristics | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '28 and 29 are not set to 1' }
        }

        It 'fails when a protection is turned off and confidential attributes need no encryption' {
            Mock Get-AdsecDsHeuristic { Set-TestHeuristic -Position 31 -Char '3' -Base (Set-TestHeuristic -Position 29 -Char '2') }
            Test-MtAdsecLdapAuthorizationHeuristics | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'BlockOwnerImplicitRights' -and $Result -match 'search, modify' -and $Result -notmatch 'AttributeAuthorizationOnLDAPAdd \|' }
        }

        It 'is Investigate when dSHeuristics cannot be read' {
            Mock Get-AdsecDsHeuristic { $null }
            Test-MtAdsecLdapAuthorizationHeuristics | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
        }
    }

    Context '7025 List Object mode' {
        It 'fails when character 3 is 1' {
            Mock Get-AdsecDsHeuristic { '001' }
            Test-MtAdsecDoListObject | Should -BeFalse
        }

        It 'passes when it is not set' {
            Mock Get-AdsecDsHeuristic { '' }
            Test-MtAdsecDoListObject | Should -BeTrue
        }
    }

    Context '7027 Recycle Bin' {
        It 'passes when the feature is enabled' {
            Mock Get-AdsecObjectByDn { New-TestEntry $DistinguishedName @{ 'msDS-EnabledFeature' = 'CN=Recycle Bin Feature,CN=Optional Features,CN=Directory Service,CN=Windows NT,CN=Services,CN=Configuration,DC=lab,DC=test' } }
            Test-MtAdsecRecycleBinDisabled | Should -BeTrue
        }

        It 'fails when it is not' {
            Mock Get-AdsecObjectByDn { New-TestEntry $DistinguishedName @{ 'msDS-EnabledFeature' = $null } }
            Test-MtAdsecRecycleBinDisabled | Should -BeFalse
        }

        It 'is Investigate when the Partitions container cannot be read' {
            Mock Get-AdsecObjectByDn { }
            Test-MtAdsecRecycleBinDisabled | Should -BeNullOrEmpty
        }
    }

    Context '7028 domain controller redundancy' {
        It 'fails with one writable domain controller, not counting RODCs or disabled ones' {
            Mock Get-AdsecDomainController {
                [pscustomobject]@{ ShortName = 'dc01'; IsReadOnly = $false; userAccountControl = '532480' }
                [pscustomobject]@{ ShortName = 'rodc1'; IsReadOnly = $true; userAccountControl = '83890176' }
                [pscustomobject]@{ ShortName = 'dc02'; IsReadOnly = $false; userAccountControl = '532482' }
            }
            Test-MtAdsecDomainControllerRedundancy | Should -BeFalse
        }

        It 'passes with two' {
            Mock Get-AdsecDomainController { 1, 2 | ForEach-Object { [pscustomobject]@{ ShortName = "dc0$_"; IsReadOnly = $false; userAccountControl = '532480' } } }
            Test-MtAdsecDomainControllerRedundancy | Should -BeTrue
        }

        It 'is Investigate when no domain controller can be read' {
            Mock Get-AdsecDomainController { }
            Test-MtAdsecDomainControllerRedundancy | Should -BeNullOrEmpty
        }
    }

    Context '7029 well-known containers' {
        It 'lists missing and deleted targets and notes redirection' {
            Mock Get-AdsecObjectByDn {
                New-TestEntry $DistinguishedName @{
                    wellKnownObjects      = @(
                        'B:32:AA312825768811D1ADED00C04FD8D5CD:OU=Workstations,DC=lab,DC=test'
                        'B:32:A9D1CA15768811D1ADED00C04FD8D5CD:CN=Users,DC=lab,DC=test'
                        'B:32:AB8153B7768811D1ADED00C04FD8D5CD:CN=LostAndFound\0ADEL:1234,CN=Deleted Objects,DC=lab,DC=test'
                        'B:32:18E2EA80684F11D2B9AA00C04F79F805:CN=Deleted Objects,DC=lab,DC=test'
                    )
                    otherWellKnownObjects = @('B:32:1EB93889E40C45DF9F0C64D23BBB6237:CN=Gone,DC=lab,DC=test')
                }
            } -ParameterFilter { $DistinguishedName -eq 'DC=lab,DC=test' }
            Mock Get-AdsecObjectByDn { New-TestEntry $DistinguishedName } -ParameterFilter { $DistinguishedName -in 'OU=Workstations,DC=lab,DC=test', 'CN=Users,DC=lab,DC=test' }
            Mock Get-AdsecObjectByDn { } -ParameterFilter { $DistinguishedName -eq 'CN=Gone,DC=lab,DC=test' }
            Test-MtAdsecWellKnownContainer | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'LostAndFound' -and $Result -match 'Managed Service Accounts' -and $Result -match 'Computers to OU=Workstations' -and $Result -notmatch '\| Users \|' }
        }
    }

    Context '7030 risky schema classes' {
        It 'lists Java classes and permissive default descriptors, and ignores safe ones' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=javaObject,CN=Schema' @{ lDAPDisplayName = 'javaObject'; defaultSecurityDescriptor = $null }
                New-TestEntry 'CN=bad,CN=Schema' @{ lDAPDisplayName = 'badClass'; defaultSecurityDescriptor = 'D:(A;;RPWPCRCCDCLCLORCWOWDSDDTSW;;;DA)(A;;RPWP;;;AU)' }
                New-TestEntry 'CN=hex,CN=Schema' @{ lDAPDisplayName = 'hexClass'; defaultSecurityDescriptor = "D:(A;;0x40000;;;$script:DomainSid-513)" }
                New-TestEntry 'CN=user,CN=Schema' @{ lDAPDisplayName = 'user'; defaultSecurityDescriptor = 'D:(A;;RPWPCRCCDCLCLORCWOWDSDDTSW;;;DA)(OA;;WP;bf967a68-0de6-11d0-a285-00aa003049e2;;PS)(OA;;CR;ab721a53-1e2f-11d0-9819-00aa0040529b;;WD)(A;;RC;;;AU)' }
            }
            Test-MtAdsecRiskySchemaClass | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'javaObject' -and $Result -match 'badClass.*Authenticated Users write all properties' -and $Result -match 'hexClass.*change permissions' -and $Result -notmatch '\| user \|' }
        }

        It 'passes on the Windows default grants, but still lists other rights on those classes' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=dnsZone,CN=Schema' @{ lDAPDisplayName = 'dnsZone'; defaultSecurityDescriptor = 'D:(A;;RPWPCRCCDCLCLORCWOWDSDDTSW;;;DA)(A;;CC;;;AU)(A;;RPLCLORC;;;WD)' }
                New-TestEntry 'CN=tpm,CN=Schema' @{ lDAPDisplayName = 'msTPM-InformationObjectsContainer'; defaultSecurityDescriptor = "D:(A;;CC;;;$script:DomainSid-515)" }
            }
            Test-MtAdsecRiskySchemaClass | Should -BeTrue
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=dnsZone,CN=Schema' @{ lDAPDisplayName = 'dnsZone'; defaultSecurityDescriptor = 'D:(A;;CCWD;;;AU)(A;;CC;;;WD)' }
            }
            Test-MtAdsecRiskySchemaClass | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dnsZone.*Authenticated Users change permissions' -and $Result -notmatch 'Authenticated Users create all' -and $Result -match 'Everyone create all child objects' }
        }

        It 'is Investigate when the schema cannot be read' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecRiskySchemaClass | Should -BeNullOrEmpty
        }
    }

    Context '7031 LAPS coverage' {
        It 'fails when LAPS is not in the schema' {
            Mock Invoke-AdsecLdapSearch { } -ParameterFilter { $BaseDN -like 'CN=Schema*' }
            Test-MtAdsecLapsCoverage | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'not deployed' }
        }

        It 'lists active computers with no password or an expired one, and skips inactive computers' {
            Mock Invoke-AdsecLdapSearch { New-TestEntry 'CN=x,CN=Schema' @{ lDAPDisplayName = 'msLAPS-PasswordExpirationTime' } } -ParameterFilter { $BaseDN -like 'CN=Schema*' }
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=ok,DC=lab,DC=test' @{ sAMAccountName = 'OK$'; lastLogonTimestamp = (Get-TestFileTime 2); 'msLAPS-PasswordExpirationTime' = (Get-TestFileTime -20) }
                New-TestEntry 'CN=none,DC=lab,DC=test' @{ sAMAccountName = 'NONE$'; lastLogonTimestamp = (Get-TestFileTime 2); 'msLAPS-PasswordExpirationTime' = $null }
                New-TestEntry 'CN=stale,DC=lab,DC=test' @{ sAMAccountName = 'STALE$'; lastLogonTimestamp = (Get-TestFileTime 2); 'msLAPS-PasswordExpirationTime' = (Get-TestFileTime 30) }
                New-TestEntry 'CN=away,DC=lab,DC=test' @{ sAMAccountName = 'AWAY$'; lastLogonTimestamp = (Get-TestFileTime 200); 'msLAPS-PasswordExpirationTime' = $null }
            } -ParameterFilter { $BaseDN -eq 'DC=lab,DC=test' }
            Test-MtAdsecLapsCoverage | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'NONE\$' -and $Result -match 'STALE\$' -and $Result -notmatch '\| OK\$' -and $Result -notmatch 'AWAY' -and $Result -match '1 computer\(s\) that have not signed in' }
        }
    }
}

Describe 'Domain controllers and protocols: 7032, 7033, 7034' -Skip:(-not $IsWindows) {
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
        Mock Get-AdsecDomainController {
            [pscustomobject]@{ DistinguishedName = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test'; dNSHostName = 'dc01.lab.test'; sAMAccountName = 'DC01$'; IsReadOnly = $false }
            [pscustomobject]@{ DistinguishedName = 'CN=DC02,OU=Domain Controllers,DC=lab,DC=test'; dNSHostName = 'dc02.lab.test'; sAMAccountName = 'DC02$'; IsReadOnly = $false }
        }
        $script:Registry = @{}
        Mock Get-AdsecRemoteRegistryValue {
            $key = "$ComputerName|$Key|$ValueName"
            if ($script:Registry.ContainsKey($key)) { [pscustomobject]@{ Status = 'Read'; Value = $script:Registry[$key]; Error = $null } }
            else { [pscustomobject]@{ Status = 'NotSet'; Value = $null; Error = $null } }
        }
    }

    It '7032 lists a domain controller where WebClient can be started, not one where it is disabled or absent' {
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = 'NotInstalled'; State = $null; StartMode = $null; Error = $null } }
        Mock Get-AdsecRemoteService { [pscustomobject]@{ Status = 'Read'; State = 'Stopped'; StartMode = 'Manual'; Error = $null } } -ParameterFilter { $ComputerName -eq 'dc01.lab.test' }
        Test-MtAdsecDcWebClientService | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc01.lab.test' -and $Result -match 'can be started' -and $Result -notmatch 'dc02' }
    }

    It '7033 counts Windows defaults by build and explicit settings' {
        $build = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion|CurrentBuildNumber'
        $script:Registry["dc01.lab.test|$build"] = '20348'
        $script:Registry["dc02.lab.test|$build"] = '26100'
        $script:Registry['dc02.lab.test|SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.1\Server|Enabled'] = 1
        Test-MtAdsecDcLegacyTls | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'TLS 1.0 \(Windows default\), TLS 1.1 \(Windows default\)' -and $text -match 'dc02.lab.test \| 26100 \| TLS 1.1 \(turned on\) \|' -and $text -notmatch 'SSL 3.0 \(' }
    }

    It '7033 passes when the old versions are turned off' {
        foreach ($dc in 'dc01.lab.test', 'dc02.lab.test') {
            $script:Registry["$dc|SOFTWARE\Microsoft\Windows NT\CurrentVersion|CurrentBuildNumber"] = '17763'
            foreach ($protocol in 'TLS 1.0', 'TLS 1.1') { $script:Registry["$dc|SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\$protocol\Server|Enabled"] = 0 }
        }
        Test-MtAdsecDcLegacyTls | Should -BeTrue
    }

    It '7034 lists a long uptime and an old newest update' {
        Mock Get-AdsecRemoteCimInstance {
            if ($ClassName -eq 'Win32_OperatingSystem') {
                $days = if ($ComputerName -eq 'dc01.lab.test') { 400 } else { 3 }
                [pscustomobject]@{ Status = 'Read'; Instances = @([pscustomobject]@{ LastBootUpTime = (Get-Date).AddDays(-$days) }); Error = $null }
            } else {
                $days = if ($ComputerName -eq 'dc01.lab.test') { 20 } else { 90 }
                [pscustomobject]@{ Status = 'Read'; Instances = @([pscustomobject]@{ HotFixID = 'KB1'; InstalledOn = (Get-Date).AddDays(-$days) }, [pscustomobject]@{ HotFixID = 'KB0'; InstalledOn = $null }); Error = $null }
            }
        }
        Test-MtAdsecDcUptimeAndUpdate | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Not restarted for 400 days' -and $Result -match 'Newest update installed (89|90) days ago' -and $Result -match '2 domain controller' }
    }

    It '7034 names a domain controller that cannot be reached' {
        Mock Get-AdsecRemoteCimInstance { [pscustomobject]@{ Status = 'Unreachable'; Instances = @(); Error = 'WinRM: no' } }
        Test-MtAdsecDcUptimeAndUpdate | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }
}

Describe 'Domain controllers and protocols: 7035' -Skip:(-not $IsWindows) {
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

    Context '7035 RID pool consumption' {
        BeforeAll {
            function New-TestPool([uint64] $Next, [uint64] $Ceiling = 1073741823) { [string][int64](($Ceiling -shl 32) -bor $Next) }
        }

        It 'passes with most of the RID space left' {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ rIDAvailablePool = (New-TestPool 4100); 'msDS-RIDPoolAllocationEnabled' = $null } }
            Test-MtAdsecRidPoolConsumption | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1,073,737,723 of 1,073,741,823 RIDs left \(100%\)' -and $Result -notmatch 'Global RID space' }
        }

        It 'fails when less than 10% is left, and when allocation is blocked' {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ rIDAvailablePool = (New-TestPool 1000000000); 'msDS-RIDPoolAllocationEnabled' = 'FALSE' } }
            Test-MtAdsecRidPoolConsumption | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '73,741,823 of 1,073,741,823 RIDs left \(6\.9%\)' -and $Result -match 'Blocked' }
        }

        It 'notes an unlocked 31st bit' {
            Mock Get-AdsecObjectByDn { [pscustomobject]@{ rIDAvailablePool = (New-TestPool 5000 2147483647); 'msDS-RIDPoolAllocationEnabled' = $null } }
            Test-MtAdsecRidPoolConsumption | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '31st bit' }
        }

        It 'is Investigate when the RID Manager object cannot be read' {
            Mock Get-AdsecObjectByDn { }
            Test-MtAdsecRidPoolConsumption | Should -BeNullOrEmpty
        }
    }
}

Describe 'Domain controllers and protocols: 7023' -Skip:(-not $IsWindows) {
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

    Context '7023 deleted object lifetime' {
        BeforeEach {
            $script:Directory = [pscustomobject]@{ tombstoneLifetime = '180'; 'msDS-deletedObjectLifetime' = '30' }
            $script:Features = @('CN=Recycle Bin Feature,CN=Optional Features,CN=Directory Service,CN=Windows NT,CN=Services,CN=Configuration,DC=lab,DC=test')
            Mock Get-AdsecObjectByDn { $script:Directory }
            Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN=Partitions,*' } { [pscustomobject]@{ 'msDS-EnabledFeature' = $script:Features } }
        }

        It 'fails when the Recycle Bin is on and the deleted object lifetime is shorter than 180 days' {
            Test-MtAdsecTombstoneLifetime | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'msDS-deletedObjectLifetime \| 30 days' -and $Result -notmatch '\| tombstoneLifetime \|' }
        }

        It 'counts an unset deleted object lifetime as the tombstone lifetime' {
            $script:Directory = [pscustomobject]@{ tombstoneLifetime = '180'; 'msDS-deletedObjectLifetime' = $null }
            Test-MtAdsecTombstoneLifetime | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'deleted object lifetime 180 days' }
        }

        It 'ignores the deleted object lifetime when the Recycle Bin is off' {
            $script:Features = @()
            Test-MtAdsecTombstoneLifetime | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Recycle Bin is not enabled' }
        }
    }
}

Describe 'Domain controllers and protocols: 7036' -Skip:(-not $IsWindows) {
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
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        $script:Controllers = @((New-TestDc 'dc01'), (New-TestDc 'dc02'))
        Mock Get-AdsecDomainController { $script:Controllers }
        $script:Registry = @{}
        Mock Get-AdsecRemoteRegistryValue {
            $key = "$ComputerName|$ValueName"
            if ($script:Registry.ContainsKey($key)) { $script:Registry[$key] } else { [pscustomobject]@{ Status = 'NotSet'; Value = $null; Error = $null } }
        }
        function Set-TestRegistry([string] $Computer, [string] $Name, $Value, [string] $Status = 'Read') {
            $script:Registry["$Computer|$Name"] = [pscustomobject]@{ Status = $Status; Value = $Value; Error = if ($Status -ne 'Read') { 'WinRM: refused DCOM: refused' } else { $null } }
        }
        function Set-TestHardened([string] $Computer) {
            Set-TestRegistry -Computer $Computer -Name 'RunAsPPL' -Value 1
            Set-TestRegistry -Computer $Computer -Name 'AllowCustomSSPsAPs' -Value 0
            Set-TestRegistry -Computer $Computer -Name 'LmCompatibilityLevel' -Value 5
        }
    }

    Context '7036 effective LSA and authentication settings' {
        It 'passes when LSA protection is on, custom packages are blocked and NTLMv1 is refused' {
            Set-TestHardened 'dc01.lab.test'
            Set-TestHardened 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'RunAsPPL' -Value 2
            Test-MtAdsecDcLsaHardening | Should -BeTrue
        }

        It 'fails on Windows defaults: LSA protection off, custom packages allowed, NTLMv1 accepted' {
            Set-TestHardened 'dc02.lab.test'
            Test-MtAdsecDcLsaHardening | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '3 setting' -and
                $text -match 'dc01\.lab\.test \| RunAsPPL \| Not set: LSA protection is off \| 1 \(on, with UEFI lock\) or 2 \(on\) \| ISM-1861; CIS 18\.9\.27\.2' -and
                $text -match 'AllowCustomSSPsAPs \| Not set' -and $text -match 'LmCompatibilityLevel \| Not set \(3\)' -and $text -notmatch 'dc02'
            }
        }

        It 'lists DSRM network sign-in, stored LM hashes, anonymous as Everyone and blank passwords' {
            Set-TestHardened 'dc01.lab.test'
            Set-TestHardened 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'DsrmAdminLogonBehavior' -Value 2
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'NoLMHash' -Value 0
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'EveryoneIncludesAnonymous' -Value 1
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LimitBlankPasswordUse' -Value 0
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'LmCompatibilityLevel' -Value 3
            Test-MtAdsecDcLsaHardening | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '5 setting' -and $text -match 'DsrmAdminLogonBehavior \| 2:' -and $text -match 'NoLMHash \| 0:' -and
                $text -match 'EveryoneIncludesAnonymous \| 1:' -and $text -match 'LimitBlankPasswordUse \| 0:' -and $text -match 'LmCompatibilityLevel \| 3:'
            }
        }

        It 'names a domain controller that cannot be read, and is Investigate when nothing else is found' {
            Set-TestHardened 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'RunAsPPL' -Value $null -Status 'Unreachable'
            Test-MtAdsecDcLsaHardening | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc01\.lab\.test: WinRM: refused' }
        }

        It 'still fails on another domain controller when one cannot be read' {
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'RunAsPPL' -Value $null -Status 'Denied'
            Test-MtAdsecDcLsaHardening | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc02\.lab\.test \| RunAsPPL' -and $Result -match 'dc01\.lab\.test' }
        }

        It 'lets a setting be excluded by name' {
            Set-TestHardened 'dc01.lab.test'
            Set-TestHardened 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'RunAsPPL' -Value 0
            Mock Get-MtSetting { @{ 'ADSEC.7036' = @('RunAsPPL') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
            Test-MtAdsecDcLsaHardening | Should -BeTrue
        }
    }
}

Describe 'Domain controllers and protocols: 7037' -Skip:(-not $IsWindows) {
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
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
    }

    Context '7037 NTLM auditing on domain controllers' {
        BeforeEach {
            Mock Get-AdsecDomainController { (New-TestDc 'dc01'), (New-TestDc 'dc02') }
            $script:Registry = @{}
            Mock Get-AdsecRemoteRegistryValue {
                $key = "$ComputerName|$ValueName"
                if ($script:Registry.ContainsKey($key)) { $script:Registry[$key] } else { [pscustomobject]@{ Status = 'NotSet'; Value = $null; Error = $null } }
            }
            function Set-TestRegistry([string] $Computer, [string] $Name, $Value, [string] $Status = 'Read') {
                $script:Registry["$Computer|$Name"] = [pscustomobject]@{ Status = $Status; Value = $Value; Error = if ($Status -ne 'Read') { 'WinRM: refused DCOM: refused' } else { $null } }
            }
            function Set-TestAudited([string] $Computer) {
                Set-TestRegistry -Computer $Computer -Name 'AuditNTLMInDomain' -Value 7; Set-TestRegistry -Computer $Computer -Name 'AuditReceivingNTLMTraffic' -Value 2; Set-TestRegistry -Computer $Computer -Name 'RestrictSendingNTLMTraffic' -Value 1
            }
        }

        It 'passes when every domain controller audits all NTLM, also when outgoing NTLM is denied' {
            Set-TestAudited 'dc01.lab.test'; Set-TestAudited 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'RestrictSendingNTLMTraffic' -Value 2
            Test-MtAdsecDcNtlmAudit | Should -BeTrue
        }

        It 'fails on the defaults, one row per setting, and shows whether NTLM is restricted' {
            Set-TestAudited 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'RestrictNTLMInDomain' -Value 1
            Test-MtAdsecDcNtlmAudit | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '3 NTLM audit setting' -and
                $text -match 'dc01\.lab\.test \| AuditNTLMInDomain \| Not set \(off\) \| 7 \(enable all\) \| CIS 2\.3\.11\.12; MDI \| Denied for domain accounts to domain servers \(1\)' -and
                $text -match 'AuditReceivingNTLMTraffic \| Not set \(off\) \| 2 \(all accounts\) \| CIS 2\.3\.11\.11; MDI' -and
                $text -match 'RestrictSendingNTLMTraffic \| Not set \(allow all, not audited\) \| 1 \(audit all\) or 2 \(deny all\) \| CIS 2\.3\.11\.13; MDI' -and $text -notmatch 'dc02'
            }
        }

        It 'fails when only some NTLM is audited' {
            Set-TestAudited 'dc01.lab.test'; Set-TestAudited 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc02.lab.test' -Name 'AuditNTLMInDomain' -Value 1
            Test-MtAdsecDcNtlmAudit | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'dc02\.lab\.test \| AuditNTLMInDomain \| 1 \(domain accounts to domain servers only\)' -and $text -match 'Not restricted \(0\)' }
        }

        It 'lets one setting be excluded by name' {
            Set-TestAudited 'dc01.lab.test'; Set-TestAudited 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'RestrictSendingNTLMTraffic' -Value 0
            Mock Get-MtSetting { @{ 'ADSEC.7037' = @('RestrictSendingNTLMTraffic') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
            Test-MtAdsecDcNtlmAudit | Should -BeTrue
        }

        It 'is Investigate when a domain controller cannot be read and nothing else is found' {
            Set-TestAudited 'dc02.lab.test'
            Set-TestRegistry -Computer 'dc01.lab.test' -Name 'AuditNTLMInDomain' -Value $null -Status 'Unreachable'
            Test-MtAdsecDcNtlmAudit | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'dc01\.lab\.test: WinRM: refused' }
        }
    }
}
