Describe 'Test-MtAdUserSpnDomainAdminDetails' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAdUserSpnDomainAdminDetails

        $script:DomainSid = 'S-1-5-21-1111-2222-3333'
        $script:AdminsDn = 'CN=Domain Admins,CN=Users,DC=contoso,DC=com'
        $script:NestedDn = 'CN=Tier0 Admins,OU=Groups,DC=contoso,DC=com'

        function New-TestUser {
            param([string] $Name, [int] $Rid, [string[]] $Spn = @(), [int] $PrimaryGroupId = 513)
            [pscustomobject]@{
                DistinguishedName    = "CN=$Name,CN=Users,DC=contoso,DC=com"
                SamAccountName       = $Name
                Sid                  = "$script:DomainSid-$Rid"
                Enabled              = $true
                PrimaryGroupId       = $PrimaryGroupId
                ServicePrincipalName = [string[]]$Spn
            }
        }

        function New-TestMember {
            param([object] $User)
            [pscustomobject]@{ DistinguishedName = $User.DistinguishedName; Sid = $User.Sid }
        }

        function New-TestOtherMember {
            param([string] $DistinguishedName, [string] $Name, [string] $ObjectClass, [switch] $Foreign)
            [pscustomobject]@{
                DistinguishedName          = $DistinguishedName
                Name                       = $Name
                ObjectClass                = $ObjectClass
                Sid                        = $null
                IsForeignSecurityPrincipal = $Foreign.IsPresent
            }
        }

        function New-TestDomainState {
            param([object[]] $Users)
            @{
                Domain           = [pscustomobject]@{ DomainSID = [pscustomobject]@{ Value = $script:DomainSid } }
                Groups           = @(
                    [pscustomobject]@{ DistinguishedName = $script:AdminsDn; Name = 'Domain Admins'; Sid = "$script:DomainSid-512" }
                    [pscustomobject]@{ DistinguishedName = $script:NestedDn; Name = 'Tier0 Admins'; Sid = "$script:DomainSid-1500" }
                )
                Users            = $Users
                ProtocolEvidence = [pscustomobject]@{}
            }
        }

        Mock -ModuleName Maester Get-MtADDomainState { $script:DomainState }
        Mock -ModuleName Maester New-MtAdProtocolConnection {
            [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Dispose -Value {} -PassThru
        }
        Mock -ModuleName Maester Get-MtLdapGroupMember -RemoveParameterType Connection {
            @($script:Members[$GroupDistinguishedName]) | Where-Object { $null -ne $_ }
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    BeforeEach {
        $script:Members = @{}
    }

    It 'fails when the built-in Administrator, the only Domain Admins member, has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500 -Spn 'HTTP/intranet.contoso.com'
        $script:DomainState = New-TestDomainState -Users @($admin, (New-TestUser -Name 'alice' -Rid 1101))
        $script:Members[$script:AdminsDn] = @(New-TestMember $admin)

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 1 |*' -and
            $Result -like '*| Administrator | HTTP/intranet.contoso.com | HTTP | intranet.contoso.com | Yes |*' -and
            $Result -notlike '*Unable to retrieve*'
        }
    }

    It 'fails when a direct member of Domain Admins has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $direct = New-TestUser -Name 'svc-direct' -Rid 1102 -Spn 'MSSQLSvc/sql01.contoso.com:1433'
        $script:DomainState = New-TestDomainState -Users @($admin, $direct)
        $script:Members[$script:AdminsDn] = @((New-TestMember $admin), (New-TestMember $direct))

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 2 |*' -and
            $Result -like '*| svc-direct | MSSQLSvc/sql01.contoso.com\:1433 | MSSQLSvc | sql01.contoso.com | Yes |*' -and
            $Result -like '*| MSSQLSvc | 1 |*'
        }
    }

    It 'fails when a member of a group nested in Domain Admins has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $nested = New-TestUser -Name 'svc-nested' -Rid 1103 -Spn 'HTTP/app01.contoso.com'
        $script:DomainState = New-TestDomainState -Users @($admin, $nested)
        $script:Members[$script:AdminsDn] = @((New-TestMember $admin), [pscustomobject]@{ DistinguishedName = $script:NestedDn; Sid = "$script:DomainSid-1500" })
        $script:Members[$script:NestedDn] = @(New-TestMember $nested)

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Get-MtLdapGroupMember -ModuleName Maester -Times 2 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 2 |*' -and
            $Result -like '*| svc-nested | HTTP/app01.contoso.com | HTTP | app01.contoso.com | Yes |*'
        }
    }

    It 'fails when a user whose primary group is Domain Admins has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $primary = New-TestUser -Name 'svc-primary' -Rid 1104 -Spn 'HTTP/app03.contoso.com' -PrimaryGroupId 512
        $script:DomainState = New-TestDomainState -Users @($admin, $primary)
        $script:Members[$script:AdminsDn] = @(New-TestMember $admin)

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 2 |*' -and
            $Result -like '*| svc-primary | HTTP/app03.contoso.com | HTTP | app03.contoso.com | Yes |*'
        }
    }

    It 'fails when a user whose primary group is nested in Domain Admins has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $primary = New-TestUser -Name 'svc-nested-primary' -Rid 1105 -Spn 'HTTP/app04.contoso.com' -PrimaryGroupId 1500
        $script:DomainState = New-TestDomainState -Users @($admin, $primary)
        $script:Members[$script:AdminsDn] = @((New-TestMember $admin), [pscustomobject]@{ DistinguishedName = $script:NestedDn; Sid = "$script:DomainSid-1500" })

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 2 |*' -and
            $Result -like '*| svc-nested-primary | HTTP/app04.contoso.com | HTTP | app04.contoso.com | Yes |*'
        }
    }

    It 'counts an SPN whose host part ends with an instance name instead of a port' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500 -Spn 'MSSQLSvc/sql02.contoso.com:SQLEXPRESS'
        $script:DomainState = New-TestDomainState -Users @($admin)
        $script:Members[$script:AdminsDn] = @(New-TestMember $admin)

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Total SPNs on Domain Admins | 1 |*' -and
            $Result -like '*| Administrator | MSSQLSvc/sql02.contoso.com\:SQLEXPRESS | MSSQLSvc | sql02.contoso.com | Yes |*'
        }
    }

    It 'passes when no Domain Admins member has an SPN' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $direct = New-TestUser -Name 'alice' -Rid 1101
        $nested = New-TestUser -Name 'bob' -Rid 1102
        $outsider = New-TestUser -Name 'svc-app' -Rid 1200 -Spn 'HTTP/app02.contoso.com'
        $script:DomainState = New-TestDomainState -Users @($admin, $direct, $nested, $outsider)
        $script:Members[$script:AdminsDn] = @((New-TestMember $admin), (New-TestMember $direct), [pscustomobject]@{ DistinguishedName = $script:NestedDn; Sid = "$script:DomainSid-1500" })
        $script:Members[$script:NestedDn] = @(New-TestMember $nested)

        Test-MtAdUserSpnDomainAdminDetails | Should -BeTrue

        Should -Invoke Get-MtADDomainState -ModuleName Maester -Times 2 -Exactly -ParameterFilter { ($Categories -join ',') -eq 'Domain,Groups,Users' }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 3 |*' -and
            $Result -like '*| Total SPNs on Domain Admins | 0 |*' -and
            $Result -like '*| Domain Admins with SPNs | 0 |*' -and
            $Result -like '*No domain administrator accounts have SPNs configured*' -and
            $Result -notlike '*svc-app*' -and
            -not $Investigate
        }
    }

    It 'lists members that are not users as not evaluated and keeps the verdict on users' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $script:DomainState = New-TestDomainState -Users @($admin)
        $script:Members[$script:AdminsDn] = @(
            (New-TestMember $admin)
            (New-TestOtherMember -DistinguishedName 'CN=SRV01,OU=Servers,DC=contoso,DC=com' -Name 'SRV01' -ObjectClass 'computer')
            (New-TestOtherMember -DistinguishedName 'CN=gmsa-app,CN=Managed Service Accounts,DC=contoso,DC=com' -Name 'gmsa-app' -ObjectClass 'msDS-GroupManagedServiceAccount')
            (New-TestOtherMember -DistinguishedName 'CN=S-1-5-21-9-9-9-1105,CN=ForeignSecurityPrincipals,DC=contoso,DC=com' -Name 'S-1-5-21-9-9-9-1105' -ObjectClass 'foreignSecurityPrincipal' -Foreign)
        )

        Test-MtAdUserSpnDomainAdminDetails | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Domain Admin Accounts | 1 |*' -and
            $Result -like '*| Members not evaluated | 3 |*' -and
            $Result -like '*| SRV01 | Computer |*' -and
            $Result -like '*| gmsa-app | Group managed service account |*' -and
            $Result -like '*| S-1-5-21-9-9-9-1105 | Foreign security principal |*' -and
            -not $Investigate
        }
    }

    It 'marks the result for investigation when a Domain Admins member cannot be resolved' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500
        $script:DomainState = New-TestDomainState -Users @($admin)
        $script:Members[$script:AdminsDn] = @(
            (New-TestMember $admin)
            [pscustomobject]@{ DistinguishedName = 'CN=Ghost,OU=Gone,DC=contoso,DC=com'; Name = ''; ObjectClass = $null; Sid = $null; IsForeignSecurityPrincipal = $false }
        )

        Test-MtAdUserSpnDomainAdminDetails | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -eq $true -and
            $Result -like '*| Unresolved members | 1 |*' -and
            $Result -like '*| CN=Ghost,OU=Gone,DC=contoso,DC=com |*'
        }
    }

    It 'fails, rather than investigates, when a user member has an SPN and another member cannot be resolved' {
        $admin = New-TestUser -Name 'Administrator' -Rid 500 -Spn 'HTTP/intranet.contoso.com'
        $script:DomainState = New-TestDomainState -Users @($admin)
        $script:Members[$script:AdminsDn] = @(
            (New-TestMember $admin)
            [pscustomobject]@{ DistinguishedName = 'CN=Ghost,OU=Gone,DC=contoso,DC=com'; Name = ''; ObjectClass = $null; Sid = $null; IsForeignSecurityPrincipal = $false }
        )

        Test-MtAdUserSpnDomainAdminDetails | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            -not $Investigate -and
            $Result -like '*| Administrator | HTTP/intranet.contoso.com | HTTP | intranet.contoso.com | Yes |*' -and
            $Result -like '*| Unresolved members | 1 |*'
        }
    }

    It 'marks the result for investigation when Domain Admins holds no user account' {
        $script:DomainState = New-TestDomainState -Users @(New-TestUser -Name 'alice' -Rid 1101)
        $script:Members[$script:AdminsDn] = @(
            (New-TestOtherMember -DistinguishedName 'CN=SRV01,OU=Servers,DC=contoso,DC=com' -Name 'SRV01' -ObjectClass 'computer')
        )

        Test-MtAdUserSpnDomainAdminDetails | Should -BeNullOrEmpty

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -eq $true -and
            $Result -like '*| Domain Admin Accounts | 0 |*' -and
            $Result -like '*No user account was found in Domain Admins*' -and
            $Result -like '*| SRV01 | Computer |*'
        }
    }

    It 'marks the result for investigation when the Domain Admins group is not in the group inventory' {
        $script:DomainState = New-TestDomainState -Users @(New-TestUser -Name 'Administrator' -Rid 500)
        $script:DomainState.Groups = @($script:DomainState.Groups | Where-Object { $_.Sid -ne "$script:DomainSid-512" })

        Test-MtAdUserSpnDomainAdminDetails | Should -BeNullOrEmpty

        Should -Invoke Get-MtLdapGroupMember -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Investigate -eq $true -and
            $Result -like '*Domain Admins group (RID 512) could not be identified*'
        }
    }

    It 'skips when the user inventory was not collected' {
        $script:DomainState = New-TestDomainState -Users $null

        Test-MtAdUserSpnDomainAdminDetails | Should -BeNullOrEmpty

        Should -Invoke Get-MtLdapGroupMember -ModuleName Maester -Times 0 -Exactly
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $SkippedBecause -eq 'Custom' -and $SkippedCustomReason -eq 'Domain, group or user data is unavailable.'
        }
    }
}
