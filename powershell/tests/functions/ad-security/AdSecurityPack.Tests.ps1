BeforeDiscovery {
    $packTests = (Resolve-Path "$PSScriptRoot/../../../../packs/ad-security/tests").Path
    $script:CheckFunctions = foreach ($file in Get-ChildItem -Path $packTests -Filter 'Test.ADSEC.*.ps1' -Recurse) {
        if ((Get-Content -Path $file.FullName -Raw) -match 'function (Test-MtAdsec\w+)') { @{ Name = $Matches[1]; File = $file.Name } }
    }
}

BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1

    function New-TestPrivilegedModel {
        param([object[]] $Members = @(), [string[]] $Sids = @())
        $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($sid in $Sids + @($Members.Sid)) { if ($sid) { [void]$set.Add($sid) } }
        [pscustomobject]@{ Groups = @(); Members = @($Members); SidSet = $set; NotExpanded = @() }
    }

    function New-TestMember {
        param([string] $Name, [string] $Rid, [string] $Class = 'user', [string[]] $Via = @('Domain Admins'), [bool] $Enabled = $true)
        $set = [System.Collections.Generic.SortedSet[string]]::new()
        foreach ($group in $Via) { [void]$set.Add($group) }
        [pscustomobject]@{ Sid = "$script:DomainSid-$Rid"; Name = $Name; DistinguishedName = "CN=$Name,CN=Users,DC=lab,DC=test"; ObjectClass = $Class; Enabled = $Enabled; Via = $set }
    }

    function New-TestDomainController {
        param([string] $Name = 'dc01', [hashtable] $Extra = @{})
        $recent = [datetime]::UtcNow.AddDays(-3).ToFileTimeUtc()
        $dc = [ordered]@{
            DistinguishedName                          = "CN=$($Name.ToUpper()),OU=Domain Controllers,DC=lab,DC=test"
            sAMAccountName                             = "$($Name.ToUpper())$"
            dNSHostName                                = "$Name.lab.test"
            userAccountControl                         = '532480'
            primaryGroupID                             = '516'
            pwdLastSet                                 = [string]$recent
            lastLogonTimestamp                         = [string]$recent
            'msDS-SupportedEncryptionTypes'            = '24'
            'msDS-AllowedToActOnBehalfOfOtherIdentity' = $null
            serverReferenceBL                          = "CN=$($Name.ToUpper()),CN=Servers,CN=Site,CN=Sites,CN=Configuration,DC=lab,DC=test"
            operatingSystem                            = 'Windows Server 2025 Datacenter'
            IsReadOnly                                 = $false
            Sid                                        = "$script:DomainSid-1000"
            ShortName                                  = $Name
        }
        foreach ($key in $Extra.Keys) { $dc[$key] = $Extra[$key] }
        [pscustomobject]$dc
    }

    # A healthy, empty domain: every check that needs data gets something valid and finds no problem.
    function Set-TestHealthyDomain {
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Invoke-AdsecLdapSearch { }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        Mock Get-AdsecPrivilegedPrincipal { New-TestPrivilegedModel }
        Mock Get-AdsecTier0Account { }
        Mock Get-AdsecDomainController { New-TestDomainController }
        Mock Get-AdsecDsHeuristic { '' }
        Mock Get-AdsecDomainObject { [pscustomobject]@{ FunctionalLevel = 10; ForestFunctionalLevel = 10; MachineAccountQuota = 0; ExpirePasswordsOnSmartCardOnly = $true } }
        Mock Get-AdsecObjectByRid {
            $recent = [string][datetime]::UtcNow.AddDays(-30).ToFileTimeUtc()
            [pscustomobject]@{ DistinguishedName = "CN=rid$Rid,CN=Users,DC=lab,DC=test"; sAMAccountName = "rid$Rid"; objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-$Rid"); userAccountControl = '514'; pwdLastSet = $recent; lastLogonTimestamp = $null; 'msDS-AllowedToActOnBehalfOfOtherIdentity' = $null }
        }
        Mock Get-AdsecObjectByDn { }
        Mock Get-AdsecGroupMember { [pscustomobject]@{ DistinguishedName = 'CN=admin1,DC=lab,DC=test'; sAMAccountName = 'admin1'; Sid = "$script:DomainSid-1500"; objectClass = @('top', 'user'); userAccountControl = '512' } }
        Mock Get-AdsecSeamlessSsoAccount { }
        Mock Get-AdsecSysvolPolicy { }
    }
}

Describe 'Every check' {
    BeforeEach { Set-TestHealthyDomain }

    It '<Name> (<File>) runs against a healthy domain and returns a result' -Skip:(-not $IsWindows) -ForEach $script:CheckFunctions {
        $result = & $Name
        $result | Should -BeIn @($true, $false, $null)
    }

    It '<Name> (<File>) is skipped, not passed, when there is no connection' -ForEach $script:CheckFunctions {
        Mock Get-AdsecLdapContext { $null }
        & $Name | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
}

Describe 'Checks pass on a healthy domain' -Skip:(-not $IsWindows) {
    BeforeEach { Set-TestHealthyDomain }

    It '<_> passes' -ForEach @(
        'Test-MtAdsecReversibleEncryption', 'Test-MtAdsecPreAuthNotRequired', 'Test-MtAdsecGuestEnabled', 'Test-MtAdsecStaleBuiltinAdminPassword',
        'Test-MtAdsecConstrainedDelegation', 'Test-MtAdsecDelegationToDomainController', 'Test-MtAdsecKrbtgtResourceDelegation',
        'Test-MtAdsecDomainControllerResourceDelegation', 'Test-MtAdsecDomainControllerWeakKerberos', 'Test-MtAdsecProtectedUsersInUse',
        'Test-MtAdsecOperatorGroupMembers', 'Test-MtAdsecFunctionalLevel', 'Test-MtAdsecMachineAccountQuota', 'Test-MtAdsecAnonymousLdapAllowed',
        'Test-MtAdsecAnonymousNspiAllowed', 'Test-MtAdsecUniquenessCheckDisabled', 'Test-MtAdsecOperatorGroupsUnprotected',
        'Test-MtAdsecDomainControllerNotSignedIn', 'Test-MtAdsecStaleDomainControllerPassword', 'Test-MtAdsecInconsistentDomainController',
        'Test-MtAdsecSeamlessSsoKeyAge', 'Test-MtAdsecSeamlessSsoWeakEncryption', 'Test-MtAdsecSeamlessSsoResourceDelegation', 'Test-MtAdsecDelegationToSeamlessSso'
    ) {
        & $_ | Should -BeTrue
    }
}

Describe 'Complete-AdsecCheck' {
    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
    }

    It 'sorts by the first column, hides _Ids and fills in the count' {
        $rows = @(
            [pscustomobject]@{ _Ids = @('b'); Account = 'bravo'; Note = 'x' }
            [pscustomobject]@{ _Ids = @('a'); Account = 'alpha'; Note = 'y' }
        )
        Complete-AdsecCheck -TestId 'ADSEC.9999' -Rows $rows -PassSummary 'ok' -FailSummary '{0} found.' | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '2 found\.' -and $text -notmatch '_Ids' -and $text.IndexOf('alpha') -lt $text.IndexOf('bravo') }
    }

    It 'passes when every row is excluded' {
        Mock Get-MtSetting { @{ 'ADSEC.9999' = @('ALPHA') } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
        $rows = @([pscustomobject]@{ _Ids = @('CN=a', 'alpha'); Account = 'alpha' })
        Complete-AdsecCheck -TestId 'ADSEC.9999' -Rows $rows -PassSummary 'all clear' -FailSummary '{0} found.' | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'all clear' }
    }
}

Describe 'Small helpers' {
    It 'Format-AdsecList caps the list' {
        Format-AdsecList -Value @('a', 'b', 'c') -Max 2 | Should -Be 'a, b and 1 more'
        Format-AdsecList -Value @('a', $null, '') | Should -Be 'a'
    }

    It 'Get-AdsecSpnHost returns the host without port or service name' {
        Get-AdsecSpnHost -Spn 'MSSQLSvc/SQL01.lab.test:1433' | Should -Be 'sql01.lab.test'
        Get-AdsecSpnHost -Spn 'ldap/dc01.lab.test/lab.test' | Should -Be 'dc01.lab.test'
        Get-AdsecSpnHost -Spn 'nohost' | Should -Be ''
    }

    It 'Get-AdsecDnBinaryDn returns the DN of a DN-binary value' {
        Get-AdsecDnBinaryDn -Value 'B:8:01000000:CN=alice,CN=Users,DC=lab,DC=test' | Should -Be 'CN=alice,CN=Users,DC=lab,DC=test'
        Get-AdsecDnBinaryDn -Value 'CN=bob,DC=lab,DC=test' | Should -Be 'CN=bob,DC=lab,DC=test'
    }

    It 'Get-AdsecDnLabel resolves foreign security principals and unescapes names' -Skip:(-not $IsWindows) {
        Mock Resolve-AdsecSid { 'Everyone' }
        Get-AdsecDnLabel -DistinguishedName 'CN=S-1-1-0,CN=ForeignSecurityPrincipals,DC=lab,DC=test' | Should -Be 'Everyone'
        Get-AdsecDnLabel -DistinguishedName 'CN=Smith\, John,OU=People,DC=lab,DC=test' | Should -Be 'Smith, John'
    }

    It 'Get-AdsecDsHeuristicChar reads 1-based positions and tolerates short values' {
        Get-AdsecDsHeuristicChar -Value '0000002' -Position 7 | Should -Be '2'
        Get-AdsecDsHeuristicChar -Value '0000002' -Position 8 | Should -Be ''
        Get-AdsecDsHeuristicChar -Value $null -Position 1 | Should -Be ''
    }
}

Describe 'Targeted failures' -Skip:(-not $IsWindows) {
    BeforeEach { Set-TestHealthyDomain }

    It '1004 flags an account without pre-authentication and notes it is Tier 0' {
        Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=svc,DC=lab,DC=test'; sAMAccountName = 'svc'; pwdLastSet = '0'; objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1600") } }
        Mock Get-AdsecPrivilegedPrincipal { New-TestPrivilegedModel -Sids "$script:DomainSid-1600" }
        Test-MtAdsecPreAuthNotRequired | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| svc \| Yes \|' -and $Result -match '1 of them are Tier 0' }
    }

    It '1008 fails when Guest is enabled and investigates when it cannot be read' {
        Mock Get-AdsecObjectByRid { [pscustomobject]@{ DistinguishedName = 'CN=Guest,CN=Users,DC=lab,DC=test'; sAMAccountName = 'Guest'; userAccountControl = '512'; lastLogonTimestamp = $null } }
        Test-MtAdsecGuestEnabled | Should -BeFalse
        Mock Get-AdsecObjectByRid { }
        Test-MtAdsecGuestEnabled | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }

    It '1009 ignores Guest in Domain Guests but flags a user whose primary group is Domain Admins' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=Guest,DC=lab,DC=test'; sAMAccountName = 'Guest'; primaryGroupID = '514'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-501"); userAccountControl = '514' }
            [pscustomobject]@{ DistinguishedName = 'CN=hidden,DC=lab,DC=test'; sAMAccountName = 'hidden'; primaryGroupID = '512'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1700"); userAccountControl = '512' }
        }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'hidden' -and $Result -match "name-of-$script:DomainSid-512" -and $Result -notmatch '\| Guest \|' }
    }

    It '1009 marks a built-in primary group and says to fix it first, but not a custom one' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=hidden,DC=lab,DC=test'; sAMAccountName = 'hidden'; primaryGroupID = '512'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1700"); userAccountControl = '512' }
            [pscustomobject]@{ DistinguishedName = 'CN=mac,DC=lab,DC=test'; sAMAccountName = 'mac'; primaryGroupID = '1105'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1701"); userAccountControl = '512' }
        }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 of them have a built-in group' -and $Result -match "\| hidden \| name-of-$script:DomainSid-512 \| Yes \|" -and $Result -match "\| mac \| name-of-$script:DomainSid-1105 \| No \|" }
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=mac,DC=lab,DC=test'; sAMAccountName = 'mac'; primaryGroupID = '1105'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1701"); userAccountControl = '512' }
        }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'mac' -and $text -notmatch 'built-in group \(relative' }
    }

    It '1009 skips a trust account whose primary group is not Tier 0, but flags one in Domain Admins' {
        # 2080 = INTERDOMAIN_TRUST_ACCOUNT (0x800) + PASSWD_NOTREQD (0x20). 1290 stands in for the trust accounts group.
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=PARTNER$,CN=Users,DC=lab,DC=test'; sAMAccountName = 'PARTNER$'; primaryGroupID = '1290'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1702"); userAccountControl = '2080' }
        }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeTrue
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=PARTNER$,CN=Users,DC=lab,DC=test'; sAMAccountName = 'PARTNER$'; primaryGroupID = '512'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1702"); userAccountControl = '2080' }
        }
        Mock Get-AdsecPrivilegedPrincipal { New-TestPrivilegedModel -Sids "$script:DomainSid-512" }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'PARTNER\$' -and $Result -match "name-of-$script:DomainSid-512" }
    }

    It '1009 still lists a trust account when the privileged groups cannot be read' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=PARTNER$,CN=Users,DC=lab,DC=test'; sAMAccountName = 'PARTNER$'; primaryGroupID = '1290'; objectClass = @('top', 'user'); objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1702"); userAccountControl = '2080' }
        }
        Mock Get-AdsecPrivilegedPrincipal { }
        Test-MtAdsecNonDefaultPrimaryGroup | Should -BeFalse
    }

    It 'password age checks default to 1095 days for users and admins and 45 days for computers' {
        Mock Invoke-AdsecLdapSearch { }
        Mock Get-AdsecObjectByRid { [pscustomobject]@{ DistinguishedName = 'CN=Administrator,CN=Users,DC=lab,DC=test'; sAMAccountName = 'Administrator'; pwdLastSet = [string][datetime]::UtcNow.AddDays(-400).ToFileTimeUtc(); userAccountControl = '512' } }
        Test-MtAdsecStaleUserPassword | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'in the last 1095 days' }
        Test-MtAdsecStaleComputerPassword | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'in the last 45 days' }
        Test-MtAdsecStaleBuiltinAdminPassword | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'changed in the last 1095 days' }
    }

    It '1016 flags a gMSA whose password is far older than its interval only' {
        $old = [string][datetime]::UtcNow.AddDays(-200).ToFileTimeUtc()
        $fresh = [string][datetime]::UtcNow.AddDays(-20).ToFileTimeUtc()
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=gmsa-old,DC=lab,DC=test'; sAMAccountName = 'gmsa-old$'; pwdLastSet = $old; 'msDS-ManagedPasswordInterval' = '30'; objectSid = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=gmsa-new,DC=lab,DC=test'; sAMAccountName = 'gmsa-new$'; pwdLastSet = $fresh; 'msDS-ManagedPasswordInterval' = '30'; objectSid = $null }
        }
        Test-MtAdsecStaleGmsaPassword | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'gmsa-old' -and $Result -notmatch 'gmsa-new' }
    }

    It '2003 flags delegation to a DC service by short or DNS name, and shows protocol transition' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=web,DC=lab,DC=test'; sAMAccountName = 'web'; userAccountControl = '16781312'; 'msDS-AllowedToDelegateTo' = @('cifs/DC01', 'http/app.lab.test'); objectSid = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=app,DC=lab,DC=test'; sAMAccountName = 'app'; userAccountControl = '512'; 'msDS-AllowedToDelegateTo' = 'http/app.lab.test'; objectSid = $null }
        }
        Test-MtAdsecDelegationToDomainController | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| web \| Yes \| cifs/DC01 \|' -and $Result -notmatch '\| app \|' }
    }

    It '2005 reports a target whose host and SPN are not found, but not one in another domain' {
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -like '(&(msDS-AllowedToDelegateTo=*)*' } {
            [pscustomobject]@{ DistinguishedName = 'CN=svc,DC=lab,DC=test'; sAMAccountName = 'svc'; 'msDS-AllowedToDelegateTo' = @('cifs/gone.lab.test', 'cifs/live.lab.test', 'cifs/far.other.test'); objectSid = $null }
        }
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -match 'live\.lab\.test' } { [pscustomobject]@{ DistinguishedName = 'CN=LIVE,DC=lab,DC=test'; objectSid = $null } }
        Test-MtAdsecDelegationToMissingService | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'cifs/gone\.lab\.test' -and $Result -notmatch 'live\.lab\.test' -and $Result -notmatch 'far\.other\.test' }
    }

    It '2008 flags a Tier 0 user that is neither sensitive nor in Protected Users' {
        Mock Get-AdsecTier0Account {
            [pscustomobject]@{ DistinguishedName = 'CN=da1,DC=lab,DC=test'; sAMAccountName = 'da1'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1800"; Via = 'Domain Admins' }
            [pscustomobject]@{ DistinguishedName = 'CN=da2,DC=lab,DC=test'; sAMAccountName = 'da2'; objectClass = @('top', 'user'); userAccountControl = '1049088'; Sid = "$script:DomainSid-1801"; Via = 'Domain Admins' }
            [pscustomobject]@{ DistinguishedName = 'CN=da3,DC=lab,DC=test'; sAMAccountName = 'da3'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1500"; Via = 'Domain Admins' }
        }
        Test-MtAdsecPrivilegedAccountDelegable | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| da1 \|' -and $Result -notmatch '\| da2 \|' -and $Result -notmatch '\| da3 \|' }
    }

    It '2012 lists Tier 0 users outside Protected Users, leaving out RID 500, members and accounts with an SPN' {
        Mock Get-AdsecObjectByRid { [pscustomobject]@{ DistinguishedName = 'CN=Protected Users,CN=Users,DC=lab,DC=test' } }
        Mock Get-AdsecGroupMember { [pscustomobject]@{ Sid = "$script:DomainSid-1801" } }
        Mock Get-AdsecTier0Account {
            [pscustomobject]@{ DistinguishedName = 'CN=da1,DC=lab,DC=test'; sAMAccountName = 'da1'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1800"; Via = 'Domain Admins'; servicePrincipalName = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=da2,DC=lab,DC=test'; sAMAccountName = 'da2'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1801"; Via = 'Domain Admins'; servicePrincipalName = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=svc,DC=lab,DC=test'; sAMAccountName = 'svc'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-1802"; Via = 'Domain Admins'; servicePrincipalName = 'http/app' }
            [pscustomobject]@{ DistinguishedName = 'CN=Administrator,DC=lab,DC=test'; sAMAccountName = 'Administrator'; objectClass = @('top', 'user'); userAccountControl = '512'; Sid = "$script:DomainSid-500"; Via = 'Domain Admins'; servicePrincipalName = $null }
        }
        Test-MtAdsecProtectedUsersInUse | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| da1 \|' -and $Result -notmatch '\| da2 \|' -and $Result -notmatch '\| svc \|' -and $Result -notmatch '\| Administrator \|' -and $Result -match '1 Tier 0 account\(s\) with a service principal name were left out' }
        Mock Get-AdsecObjectByRid { }
        Test-MtAdsecProtectedUsersInUse | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'does not exist' }
    }

    It '2009 flags service accounts without AES, including unset ones' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=sql,DC=lab,DC=test'; sAMAccountName = 'sql'; 'msDS-SupportedEncryptionTypes' = $null; servicePrincipalName = 'MSSQLSvc/sql01'; pwdLastSet = '0'; objectSid = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=web,DC=lab,DC=test'; sAMAccountName = 'web'; 'msDS-SupportedEncryptionTypes' = '4'; servicePrincipalName = 'http/web'; pwdLastSet = '0'; objectSid = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=aes,DC=lab,DC=test'; sAMAccountName = 'aes'; 'msDS-SupportedEncryptionTypes' = '24'; servicePrincipalName = 'http/aes'; pwdLastSet = '0'; objectSid = $null }
        }
        Test-MtAdsecServiceAccountWithoutAes | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| sql \| Not set' -and $Result -match '\| web \|' -and $Result -notmatch '\| aes \|' }
    }

    It '2011 flags weak certificate mappings and ignores strong ones' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=weak,DC=lab,DC=test'; sAMAccountName = 'weak'; altSecurityIdentities = @('X509:<I>DC=test,CN=CA<S>CN=weak', 'X509:<RFC822>weak@lab.test'); userAccountControl = '512'; objectSid = $null }
            [pscustomobject]@{ DistinguishedName = 'CN=strong,DC=lab,DC=test'; sAMAccountName = 'strong'; altSecurityIdentities = 'X509:<I>DC=test,CN=CA<SR>0a1b2c'; userAccountControl = '512'; objectSid = $null }
        }
        Test-MtAdsecWeakCertificateMapping | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '\| weak \| <I><S>, <RFC822> \|' -and $text -notmatch '\| strong \|' }
    }

    It '3007 lists operator group members and 3009 a computer in Domain Admins but not a DC' {
        Mock Get-AdsecPrivilegedPrincipal {
            New-TestPrivilegedModel -Members @(
                New-TestMember -Name 'backup' -Rid 1900 -Via 'Backup Operators'
                New-TestMember -Name 'APP01$' -Rid 1901 -Class 'computer' -Via 'Domain Admins'
                New-TestMember -Name 'DC01$' -Rid 1000 -Class 'computer' -Via 'Domain Controllers'
            )
        }
        Test-MtAdsecOperatorGroupMembers | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| backup \| Backup Operators \|' }
        Test-MtAdsecComputerInPrivilegedGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'APP01\$' -and $Result -notmatch 'DC01\$' }
    }

    It '3009 flags the Domain Computers group nested in a Tier 0 group' {
        Mock Get-AdsecPrivilegedPrincipal {
            New-TestPrivilegedModel -Members @(
                New-TestMember -Name 'Domain Computers' -Rid 515 -Class 'group' -Via 'Administrators'
                New-TestMember -Name 'Some Group' -Rid 1902 -Class 'group' -Via 'Domain Admins'
            )
        }
        Test-MtAdsecComputerInPrivilegedGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Domain Computers' -and $Result -match 'every computer in the domain is privileged' -and $Result -notmatch 'Some Group' }
    }

    It '3006 skips operator groups that dSHeuristics excludes from protection' {
        Mock Get-AdsecPrivilegedPrincipal { New-TestPrivilegedModel -Members @(New-TestMember -Name 'printer' -Rid 1950 -Via 'Print Operators') }
        Mock Get-AdsecObjectBySid { [pscustomobject]@{ objectSid = (ConvertTo-TestSidBytes -Sid "$script:DomainSid-1950"); adminCount = $null } }
        Test-MtAdsecPrivilegedWithoutAdminCount | Should -BeFalse
        Mock Get-AdsecDsHeuristic { '0000000001000004' }
        Test-MtAdsecPrivilegedWithoutAdminCount | Should -BeTrue
    }

    It '3013 flags Everyone in Pre-Windows 2000 Compatible Access but not Authenticated Users' {
        Mock Invoke-AdsecLdapSearch { [pscustomobject]@{ DistinguishedName = 'CN=Pre-Windows 2000 Compatible Access,CN=Builtin,DC=lab,DC=test'; member = @('CN=S-1-5-11,CN=ForeignSecurityPrincipals,DC=lab,DC=test', 'CN=S-1-1-0,CN=ForeignSecurityPrincipals,DC=lab,DC=test') } }
        Test-MtAdsecPreWindows2000Access | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| Everyone \| S-1-1-0 \|' -and $Result -notmatch 'S-1-5-11' }
    }

    It '3016 flags a Tier 0 account cached on an RODC' {
        Mock Get-AdsecDomainController { New-TestDomainController -Name 'rodc1' -Extra @{ IsReadOnly = $true; primaryGroupID = '521'; userAccountControl = '83890176' } }
        Mock Get-AdsecPrivilegedPrincipal { New-TestPrivilegedModel -Members @(New-TestMember -Name 'da1' -Rid 1800) }
        Mock Get-AdsecObjectByDn { [pscustomobject]@{ DistinguishedName = 'CN=RODC1,OU=Domain Controllers,DC=lab,DC=test'; 'msDS-RevealedList' = @('B:8:00000000:CN=da1,CN=Users,DC=lab,DC=test', 'B:8:00000000:CN=user9,CN=Users,DC=lab,DC=test') } }
        Test-MtAdsecPrivilegedCachedOnRodc | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '\| da1 \| rodc1 \|' -and $Result -notmatch 'user9' }
    }

    It '7003, 7004, 7005 and 7006 read their dSHeuristics positions' {
        Mock Get-AdsecDsHeuristic { '000000210100000F00021' }
        Test-MtAdsecAnonymousLdapAllowed | Should -BeFalse
        Test-MtAdsecAnonymousNspiAllowed | Should -BeFalse
        Test-MtAdsecUniquenessCheckDisabled | Should -BeFalse
        Test-MtAdsecOperatorGroupsUnprotected | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Account Operators, Server Operators, Print Operators, Backup Operators' }
        Mock Get-AdsecDsHeuristic { $null }
        Test-MtAdsecAnonymousLdapAllowed | Should -BeNullOrEmpty
    }

    It '7011 flags a computer with the DC flag but the wrong primary group and no server object' {
        Mock Get-AdsecDomainController { New-TestDomainController -Name 'fake' -Extra @{ primaryGroupID = '515'; serverReferenceBL = $null } }
        Test-MtAdsecInconsistentDomainController | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'primary group 515' -and $Result -match 'No server object' }
    }

    It '7012 passes when eliminated or native, and fails during migration or on FRS' {
        $global = 'CN=DFSR-GlobalSettings,CN=System,DC=lab,DC=test'
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq $global } { [pscustomobject]@{ 'msDFSR-Flags' = '48' } }
        Test-MtAdsecSysvolReplicationFrs | Should -BeTrue
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq $global } { [pscustomobject]@{ 'msDFSR-Flags' = '32' } }
        Test-MtAdsecSysvolReplicationFrs | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'Redirected \(32\)' }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -eq $global } { [pscustomobject]@{ 'msDFSR-Flags' = $null } }
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN=Domain System Volume,*' } { [pscustomobject]@{ DistinguishedName = 'x' } }
        Test-MtAdsecSysvolReplicationFrs | Should -BeTrue
        Mock Get-AdsecObjectByDn -ParameterFilter { $DistinguishedName -like 'CN=Domain System Volume,*' } { }
        Test-MtAdsecSysvolReplicationFrs | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'FRS \(File Replication Service\)' }
    }

    It '7013 fails when ms-Mcs-AdmPwd is not confidential and passes when it is absent' {
        Mock Get-AdsecObjectByDn { [pscustomobject]@{ searchFlags = '8' } }
        Test-MtAdsecLegacyLapsConfidential | Should -BeFalse
        Mock Get-AdsecObjectByDn { [pscustomobject]@{ searchFlags = '904' } }
        Test-MtAdsecLegacyLapsConfidential | Should -BeTrue
        Mock Get-AdsecObjectByDn { }
        Test-MtAdsecLegacyLapsConfidential | Should -BeTrue
    }

    It '8003 flags an outbound forest trust with SID history, but not an inbound one' {
        Mock Invoke-AdsecLdapSearch {
            [pscustomobject]@{ DistinguishedName = 'CN=partner.test,CN=System,DC=lab,DC=test'; trustPartner = 'partner.test'; flatName = 'PARTNER'; trustAttributes = '72'; trustDirection = '3' }
            [pscustomobject]@{ DistinguishedName = 'CN=inbound.test,CN=System,DC=lab,DC=test'; trustPartner = 'inbound.test'; flatName = 'INBOUND'; trustAttributes = '72'; trustDirection = '1' }
        }
        Test-MtAdsecForestTrustSidHistory | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'partner\.test' -and $text -notmatch 'inbound\.test' -and $text -match 'TREAT_AS_EXTERNAL' }
    }

    It '9502 fails when the seamless SSO account has no encryption types set' {
        Mock Get-AdsecSeamlessSsoAccount { [pscustomobject]@{ DistinguishedName = 'CN=AZUREADSSOACC,DC=lab,DC=test'; sAMAccountName = 'AZUREADSSOACC$'; 'msDS-SupportedEncryptionTypes' = $null; objectSid = $null } }
        Test-MtAdsecSeamlessSsoWeakEncryption | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'Not set \(RC4 by default\)' }
    }
}

Describe 'Group Policy file checks with no connection' -Skip:(-not $IsWindows) {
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
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        Mock Get-AdsecLdapContext { New-TestLdapContext }
        Mock Get-AdsecPrivilegedPrincipal { New-TestModel }
        Mock Get-AdsecCriticalGpoLink { $script:Critical }
        Mock Resolve-AdsecSid { param($Sid) "name-of-$Sid" }
        $script:Critical = @{}
        $script:Gpos = @()
        Mock Get-AdsecSysvolPolicy { $script:Gpos }
    }

    It 'skips each of these checks when there is no connection' {
        Mock Get-AdsecLdapContext { $null }
        foreach ($check in 'Test-MtAdsecGpoRightsAssignment', 'Test-MtAdsecGpoTaskPreference', 'Test-MtAdsecGpoScriptPath', 'Test-MtAdsecGpoShortcutTarget', 'Test-MtAdsecGpoLlmnr', 'Test-MtAdsecGpoReversibleEncryption', 'Test-MtAdsecSysvolExecutableChange') {
            & $check | Should -BeNullOrEmpty
        }
        Should -Invoke Add-MtTestResultDetail -Times 7 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
}

Describe 'Server checks with no connection' -Skip:(-not $IsWindows) {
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

    It 'skips each of these checks when there is no connection' {
        Mock Get-AdsecLdapContext { $null }
        $checks = 'Test-MtAdsecCaSubjectAltNameFlag', 'Test-MtAdsecCaManagementPermissions', 'Test-MtAdsecCaWebEnrollmentRelay', 'Test-MtAdsecCaRpcEncryption', 'Test-MtAdsecCaSecurityExtensionDisabled',
        'Test-MtAdsecDcSpoolerService', 'Test-MtAdsecDcLdapSigning', 'Test-MtAdsecDcChannelBindingRequired', 'Test-MtAdsecDcNetlogonSecureChannel', 'Test-MtAdsecDnsZoneTransfer', 'Test-MtAdsecDnsInsecureUpdate'
        foreach ($check in $checks) { & $check | Should -BeNullOrEmpty }
        Should -Invoke Add-MtTestResultDetail -Times 11 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
}

Describe 'Further LDAP checks with no connection' {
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

    It 'skips each of these checks when there is no connection' {
        Mock Get-AdsecLdapContext { $null }
        $checks = 'Test-MtAdsecUnusedGmsa', 'Test-MtAdsecPsoTarget', 'Test-MtAdsecUserServicePrincipalName', 'Test-MtAdsecPrivilegedPasswordPolicy', 'Test-MtAdsecHiddenPrimaryGroup',
        'Test-MtAdsecInstallReplicaRight', 'Test-MtAdsecDpapiBackupKeyAccess', 'Test-MtAdsecLdapIpDenyList', 'Test-MtAdsecRecentObject', 'Test-MtAdsecPasswordAgeReset'
        foreach ($check in $checks) { & $check | Should -BeNullOrEmpty }
        Should -Invoke Add-MtTestResultDetail -Times 10 -Exactly -ParameterFilter { $SkippedBecause -eq 'Custom' }
    }
}
