BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Hybrid identity: 9505' -Skip:(-not $IsWindows) {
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

    Context '9505 Entra Kerberos server key' {
        BeforeEach {
            $script:KeySet = (Get-Date).AddDays(-30)
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=krbtgt_AzureAD,CN=Users,DC=lab,DC=test' @{ sAMAccountName = 'krbtgt_AzureAD'; pwdLastSet = [string]$script:KeySet.ToFileTimeUtc(); userAccountControl = '514' }
            }
        }

        It 'passes when the key was rotated in the last 180 days' {
            Test-MtAdsecEntraKerberosKeyAge | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'rotated 30 day' }
        }

        It 'fails when the key is older than 180 days' {
            $script:KeySet = (Get-Date).AddDays(-400)
            Test-MtAdsecEntraKerberosKeyAge | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'krbtgt_AzureAD \| .* \| 400 \|' }
        }

        It 'passes as not applicable when Entra Kerberos is not set up' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecEntraKerberosKeyAge | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'does not use Microsoft Entra Kerberos' }
        }

        It 'is Investigate when the search fails' {
            Mock Invoke-AdsecLdapSearch { throw 'LDAP error' }
            Test-MtAdsecEntraKerberosKeyAge | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'LDAP error' }
        }
    }
}

Describe 'Hybrid identity: 9506' -Skip:(-not $IsWindows) {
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

    Context '9506 Tier 0 accounts synchronised to Entra ID' {
        It 'lists enabled Tier 0 users with the sync anchor' {
            $anchor = [guid]'11111111-2222-3333-4444-555555555555'
            Mock Get-AdsecTier0Account {
                New-TestUser -Name 'synced-admin' -Rid '1201' -Values @{ 'mS-DS-ConsistencyGuid' = $anchor.ToByteArray(); userPrincipalName = 'synced-admin@lab.test' }
                New-TestUser 'cloud-free' '1202'
                New-TestUser -Name 'disabled-synced' -Rid '1203' -Values @{ 'mS-DS-ConsistencyGuid' = $anchor.ToByteArray() } -Uac '514'
            }
            Test-MtAdsecTier0Synchronized | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 enabled Tier 0' -and $text -match 'synced-admin@lab\.test \| 11111111-2222-3333-4444-555555555555' -and $text -notmatch 'cloud-free|disabled-synced' }
        }

        It 'passes when no Tier 0 user carries the anchor' {
            Mock Get-AdsecTier0Account { New-TestUser 'admin' '1103' }
            Test-MtAdsecTier0Synchronized | Should -BeTrue
        }
    }
}
