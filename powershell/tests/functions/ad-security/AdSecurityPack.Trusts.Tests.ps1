BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'Trusts: 8004' -Skip:(-not $IsWindows) {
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

    Context '8004 selective authentication' {
        It 'lists outbound forest and external trusts without selective authentication, not inbound, in-forest or selective ones' {
            Mock Invoke-AdsecLdapSearch {
                [pscustomobject]@{ DistinguishedName = 'CN=partner.test,CN=System,DC=lab,DC=test'; trustPartner = 'partner.test'; trustAttributes = '8'; trustDirection = '3'; trustType = '2'; flatName = 'PARTNER' }
                [pscustomobject]@{ DistinguishedName = 'CN=old.test,CN=System,DC=lab,DC=test'; trustPartner = 'old.test'; trustAttributes = '4'; trustDirection = '2'; trustType = '2'; flatName = 'OLD' }
                [pscustomobject]@{ DistinguishedName = 'CN=sel.test,CN=System,DC=lab,DC=test'; trustPartner = 'sel.test'; trustAttributes = '24'; trustDirection = '3'; trustType = '2'; flatName = 'SEL' }
                [pscustomobject]@{ DistinguishedName = 'CN=child.lab.test,CN=System,DC=lab,DC=test'; trustPartner = 'child.lab.test'; trustAttributes = '32'; trustDirection = '3'; trustType = '2'; flatName = 'CHILD' }
                [pscustomobject]@{ DistinguishedName = 'CN=in.test,CN=System,DC=lab,DC=test'; trustPartner = 'in.test'; trustAttributes = '8'; trustDirection = '1'; trustType = '2'; flatName = 'IN' }
                [pscustomobject]@{ DistinguishedName = 'CN=REALM,CN=System,DC=lab,DC=test'; trustPartner = 'REALM'; trustAttributes = '0'; trustDirection = '3'; trustType = '3'; flatName = 'REALM' }
            }
            Test-MtAdsecTrustSelectiveAuthentication | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $Result -match '2 outbound' -and $Result -match 'partner\.test \| Forest' -and $Result -match 'old\.test \| External' -and
                $Result -notmatch 'sel\.test' -and $Result -notmatch 'child\.lab' -and $Result -notmatch 'in\.test' -and $Result -notmatch 'REALM'
            }
        }

        It 'passes without trusts' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecTrustSelectiveAuthentication | Should -BeTrue
        }
    }
}

Describe 'Trusts: 8005' -Skip:(-not $IsWindows) {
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

    Context '8005 trust protocols' {
        It 'lists downlevel trusts and trusts without AES, and skips trusts in the forest' {
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=nt4,CN=System,DC=lab,DC=test' @{ trustPartner = 'NT4DOM'; trustType = '1'; trustAttributes = '0'; trustDirection = '3' }
                New-TestEntry 'CN=rc4.test,CN=System,DC=lab,DC=test' @{ trustPartner = 'rc4.test'; trustType = '2'; trustAttributes = '8'; trustDirection = '3'; 'msDS-SupportedEncryptionTypes' = '4' }
                New-TestEntry 'CN=aes.test,CN=System,DC=lab,DC=test' @{ trustPartner = 'aes.test'; trustType = '2'; trustAttributes = '4'; trustDirection = '2'; 'msDS-SupportedEncryptionTypes' = '24' }
                New-TestEntry 'CN=child.lab.test,CN=System,DC=lab,DC=test' @{ trustPartner = 'child.lab.test'; trustType = '2'; trustAttributes = '32'; trustDirection = '3' }
            }
            Test-MtAdsecTrustWeakProtocol | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'NT4DOM' -and $Result -match 'rc4.test' -and $Result -notmatch 'aes.test' -and $Result -notmatch 'child.lab.test' }
        }

        It 'passes with no trusts' {
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecTrustWeakProtocol | Should -BeTrue
        }
    }
}
