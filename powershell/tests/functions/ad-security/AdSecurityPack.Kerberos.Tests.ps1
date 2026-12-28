BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Kerberos and delegation: 2013' -Skip:(-not $IsWindows) {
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

    It '2013 lists enabled users with SPNs and notes the Tier 0 ones' {
        Mock Invoke-AdsecLdapSearch {
            (New-TestUserEntry -Name 'svc-sql' -Rid 1100 -Extra @{ servicePrincipalName = @('MSSQLSvc/sql01.lab.test:1433', 'MSSQLSvc/sql01.lab.test'); pwdLastSet = (Get-TestFileTime 900); 'msDS-SupportedEncryptionTypes' = $null })
            (New-TestUserEntry -Name 'svc-web' -Rid 1200 -Extra @{ servicePrincipalName = 'HTTP/web.lab.test'; pwdLastSet = (Get-TestFileTime 10); 'msDS-SupportedEncryptionTypes' = '24' })
        }
        Test-MtAdsecUserServicePrincipalName | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 enabled user' -and $Result -match '1 of them are Tier 0' -and $Result -match 'svc-sql \| Yes' -and $Result -match 'RC4 by default' }
    }
}

Describe 'Kerberos and delegation: 2014' -Skip:(-not $IsWindows) {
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

    Context '2014 duplicate SPNs' {
        It 'lists an SPN held by two accounts, compared without regard to case' {
            Mock Invoke-AdsecLdapSearch {
                (New-TestUserEntry -Name 'svc-a' -Rid 1201 -Extra @{ servicePrincipalName = @('HTTP/app.lab.test', 'HTTP/app') })
                (New-TestUserEntry -Name 'svc-b' -Rid 1202 -Extra @{ servicePrincipalName = 'http/APP.lab.test' })
                (New-TestUserEntry -Name 'svc-c' -Rid 1203 -Extra @{ servicePrincipalName = 'MSSQLSvc/sql01' })
            }
            Test-MtAdsecDuplicateSpn | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 service principal name' -and $Result -match 'svc-a, svc-b' -and $Result -notmatch 'sql01' -and $Result -match 'Only the connected domain' }
        }

        It 'passes without duplicates' {
            Mock Invoke-AdsecLdapSearch { New-TestUserEntry -Name 'svc-a' -Rid 1201 -Extra @{ servicePrincipalName = 'HTTP/app' } }
            Test-MtAdsecDuplicateSpn | Should -BeTrue
        }

        It 'is Investigate when the search fails' {
            Mock Invoke-AdsecLdapSearch { throw 'no' }
            Test-MtAdsecDuplicateSpn | Should -BeNullOrEmpty
        }
    }
}

Describe 'Kerberos and delegation: 2001' -Skip:(-not $IsWindows) {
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

    It '2001 marks domain controllers' {
        Mock Get-AdsecDomainController { [pscustomobject]@{ DistinguishedName = 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test' } }
        Mock Invoke-AdsecLdapSearch {
            New-TestEntry 'CN=DC01,OU=Domain Controllers,DC=lab,DC=test' @{ sAMAccountName = 'DC01$'; userAccountControl = '532480'; 'msDS-AllowedToDelegateTo' = 'cifs/fs1' }
            New-TestEntry 'CN=svc,DC=lab,DC=test' @{ sAMAccountName = 'svc'; userAccountControl = '512'; 'msDS-AllowedToDelegateTo' = 'http/web' }
        }
        Test-MtAdsecConstrainedDelegation | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'DC01\$ \| Yes: remove it' -and $text -match 'svc \| No' }
    }
}
