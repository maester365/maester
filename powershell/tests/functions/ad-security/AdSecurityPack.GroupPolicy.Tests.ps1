BeforeAll {
    . $PSScriptRoot/AdSecurityPack.TestHelpers.ps1
}

Describe 'ADSEC.6001 GPO allows LM hashes' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:GetChanges = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2'
        $script:GetChangesAll = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2'
    }

    BeforeEach {
        Mock Add-MtTestResultDetail { }
        Mock Get-MtSetting { $Default }
        $script:Context = New-TestLdapContext
        $script:Context | Add-Member -NotePropertyName SysvolStatus -NotePropertyValue 'opened on \\dc01.lab.test\SYSVOL as LAB\tester.' -Force
        Mock Get-AdsecLdapContext { $script:Context }
        $script:Gpos = @()
        Mock Get-AdsecSysvolPolicy { $script:Gpos }

        function New-TestGpo {
            param([string] $Name, [string] $NoLmHash, [switch] $Unreadable)
            $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString())
            if ($null -ne $NoLmHash -and $NoLmHash -ne '') {
                $secEdit = Join-Path $folder 'Machine\Microsoft\Windows NT\SecEdit'
                New-Item -ItemType Directory -Path $secEdit -Force | Out-Null
                "[Unicode]`r`nUnicode=yes`r`n[Registry Values]`r`nMACHINE\System\CurrentControlSet\Control\Lsa\NoLMHash=4,$NoLmHash" |
                    Set-Content -LiteralPath (Join-Path $secEdit 'GptTmpl.inf') -Encoding Unicode
            } else {
                New-Item -ItemType Directory -Path $folder -Force | Out-Null
            }
            [pscustomobject]@{ DisplayName = $Name; DistinguishedName = "CN={$Name},CN=Policies"; Guid = "{$Name}"; FileSysPath = $folder; Readable = -not $Unreadable
                ReadError = if ($Unreadable) { "\\dc01\SysVol\{$Name}: Access is denied." } else { $null } }
        }
    }

    It 'fails for a GPO that sets NoLMHash to 0' {
        $script:Gpos = @((New-TestGpo -Name 'Legacy' -NoLmHash '0'), (New-TestGpo -Name 'Secure' -NoLmHash '1'), (New-TestGpo -Name 'Empty'))
        Test-MtAdsecGpoAllowsLmHash | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Legacy' -and $Result -notmatch 'Secure' }
    }

    It 'passes when no GPO allows LM hashes' {
        $script:Gpos = @((New-TestGpo -Name 'Secure' -NoLmHash '1'), (New-TestGpo -Name 'Empty'))
        Test-MtAdsecGpoAllowsLmHash | Should -BeTrue
    }

    It 'reports Investigate when nothing was found but some GPOs could not be read' {
        $script:Gpos = @((New-TestGpo -Name 'Secure' -NoLmHash '1'), (New-TestGpo -Name 'Hidden' -Unreadable))
        Test-MtAdsecGpoAllowsLmHash | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter {
            $Investigate -and $Result -match 'Hidden' -and $Result -match 'Access is denied' -and $Result -match 'SYSVOL session: opened'
        }
    }

    It 'still fails, and names the unreadable GPOs, when a readable GPO allows LM hashes' {
        $script:Gpos = @((New-TestGpo -Name 'Legacy' -NoLmHash '0'), (New-TestGpo -Name 'Hidden' -Unreadable))
        Test-MtAdsecGpoAllowsLmHash | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Legacy' -and $Result -match 'could not be read' }
    }

    It 'reports Investigate when no GPO can be listed at all' {
        $script:Gpos = @()
        Test-MtAdsecGpoAllowsLmHash | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate }
    }
}

Describe 'Group Policy: 6002, 6004' -Skip:(-not $IsWindows) {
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

    It '6002 and 6003 report GPO editors and owners, marking GPOs linked to the domain' {
        $bytes = ConvertTo-TestSecurityDescriptorBytes -Owner $script:Helpdesk -Acl (& { $a = New-TestAcl; Add-TestObjectAce -Acl $a -Sid $script:Helpdesk -Mask 0x20; Add-TestObjectAce -Acl $a -Sid 'S-1-5-11' -Mask 0x100 -ObjectType ([guid]'edacfd8f-ffb3-11d1-b41d-00a0c968f939'); , $a })
        Mock Invoke-AdsecLdapSearch -ParameterFilter { $Filter -eq '(objectClass=groupPolicyContainer)' } {
            [pscustomobject]@{ DistinguishedName = 'CN={AAAA},CN=Policies,CN=System,DC=lab,DC=test'; cn = '{AAAA}'; displayName = 'Baseline'; nTSecurityDescriptor = $bytes }
        }
        Mock Get-AdsecCriticalGpoLink { @{ '{aaaa}' = 'Domain' } }
        Test-MtAdsecGpoEditPermissions | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '\| Baseline \| Domain \|' -and $text -match 'WriteProperty \(all properties\)' -and $text -notmatch 'S-1-5-11' -and $text -match '1 of them are on GPOs linked' }
        Test-MtAdsecGpoOwner | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "\| Baseline \| name-of-$script:Helpdesk \| Domain \|" }
    }

    It '6004 reports gPLink write on the Domain Controllers OU' {
        $script:Plain = New-TestDescriptor -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Da -Mask 0xF01FF }
        $script:DcOu = New-TestDescriptor -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0x20 -ObjectType ([guid]'f30e3bbe-9ff0-11d1-b603-0000f80367c1') }
        Mock Get-AdsecSecurityDescriptor { $script:Plain }
        Mock Get-AdsecSecurityDescriptor { $script:DcOu } -ParameterFilter { $DistinguishedName -like 'OU=Domain Controllers,*' }
        Test-MtAdsecGpoLinkPermissions | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '\| Domain Controllers OU \|' -and $text -match 'WriteProperty \(gPLink\)' }
    }

    It '6004 still reports gPLink write held by a group that is Tier 0 only through an operator group' {
        $model = New-TestModel
        [void]$model.SidSet.Add($script:Helpdesk)
        $trustees = [System.Collections.Generic.HashSet[string]]::new([string[]]@($model.SidSet | Where-Object { $_ -ne $script:Helpdesk }), [System.StringComparer]::OrdinalIgnoreCase)
        $model | Add-Member -NotePropertyName TrusteeSidSet -NotePropertyValue $trustees
        Mock Get-AdsecPrivilegedPrincipal { $model }
        $script:Plain = New-TestDescriptor -Build { param($acl) Add-TestObjectAce -Acl $acl -Sid $script:Helpdesk -Mask 0x20 -ObjectType ([guid]'f30e3bbe-9ff0-11d1-b603-0000f80367c1') }
        Mock Get-AdsecSecurityDescriptor { $script:Plain }
        Test-MtAdsecGpoLinkPermissions | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match "name-of-$script:Helpdesk" -and $text -match 'WriteProperty \(gPLink\)' }
    }
}

Describe 'Group Policy: 6005, 6006, 6007, 6008, 6009, 6010, 6011' -Skip:(-not $IsWindows) {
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

    Context 'ADSEC.6005 user rights' {
        It 'fails for a powerful right granted outside Tier 0, and ignores Tier 0 and service SIDs' {
            $script:Gpos = @(New-TestGpo -Name 'Servers' -Files @{
                    'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[Privilege Rights]`r`nSeDebugPrivilege = *S-1-5-32-544,*$script:DomainSid-1105`r`nSeImpersonatePrivilege = *S-1-5-6,*S-1-5-19,*S-1-5-20,*S-1-5-32-568`r`nSeBackupPrivilege = *S-1-5-32-551`r`nSeInteractiveLogonRight = *S-1-5-11"
                })
            Test-MtAdsecGpoRightsAssignment | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 grant' -and $Result -match 'SeDebugPrivilege' -and $Result -match "name-of-$script:DomainSid-1105" -and $Result -notmatch 'S-1-5-11' }
        }

        It 'passes when only Tier 0 holds the rights' {
            $script:Gpos = @(New-TestGpo -Name 'Default Domain Controllers Policy' -Files @{
                    'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[Privilege Rights]`r`nSeBackupPrivilege = *S-1-5-32-544,*S-1-5-32-551"
                })
            Test-MtAdsecGpoRightsAssignment | Should -BeTrue
        }

        It 'lists a per-service SID only in a GPO that applies to domain controllers' {
            $sql = 'S-1-5-80-3880718306-3832830129-1677859214-2598158968-1052248003'
            $script:Gpos = @(New-TestGpo -Name 'SQL servers' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[Privilege Rights]`r`nSeAssignPrimaryTokenPrivilege = *S-1-5-19,*S-1-5-20,*$sql" })
            Test-MtAdsecGpoRightsAssignment | Should -BeTrue
            $script:Critical = @{ $script:Gpos[0].Guid.ToLowerInvariant() = 'Domain Controllers OU' }
            Test-MtAdsecGpoRightsAssignment | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 grant' -and $Result -match 'Domain Controllers OU' -and $Result -match 'SeAssignPrimaryTokenPrivilege' -and $Result -match 'a per-service SID' -and $Result -notmatch 'possibly deleted' }
        }
        It 'lists rights no one should hold even for Tier 0, but not for SYSTEM' {
            $script:Gpos = @(New-TestGpo -Name 'Default Domain Controllers Policy' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[Privilege Rights]`r`nSeSyncAgentPrivilege = *S-1-5-32-544`r`nSeTcbPrivilege = *S-1-5-18`r`nSeBackupPrivilege = *S-1-5-32-544" })
            Test-MtAdsecGpoRightsAssignment | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 grant' -and $Result -match 'SeSyncAgentPrivilege' -and $Result -notmatch 'SeTcbPrivilege' -and $Result -notmatch 'SeBackupPrivilege' }
        }
        It 'lists a grant written as a name' {
            $script:Gpos = @(New-TestGpo -Name 'Old' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[Privilege Rights]`r`nSeTcbPrivilege = svc-legacy" })
            Test-MtAdsecGpoRightsAssignment | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'svc-legacy \(a name, not a SID\)' }
        }
    }

    Context 'ADSEC.6006 scheduled tasks' {
        It 'lists an immediate task with its account and command, and skips disabled and delete items' {
            $xml = '<?xml version="1.0" encoding="utf-8"?><ScheduledTasks clsid="{CC63F200-7309-4ba0-B154-A71CD118DBCC}">' +
            '<ImmediateTaskV2 clsid="{9756B581-76EC-4169-9AFC-0CA8D43ADB5F}" name="Deploy agent"><Properties action="C" name="Deploy agent" runAs="NT AUTHORITY\System"><Task version="1.3"><Actions Context="Author"><Exec><Command>\\fs01\agent\setup.exe</Command><Arguments>/quiet</Arguments></Exec></Actions></Task></Properties></ImmediateTaskV2>' +
            '<TaskV2 clsid="{D8896631-B747-47a7-84A6-C155337F3BC8}" name="Old" disabled="1"><Properties action="C" name="Old"/></TaskV2>' +
            '<TaskV2 clsid="{D8896631-B747-47a7-84A6-C155337F3BC8}" name="Gone"><Properties action="D" name="Gone"/></TaskV2>' +
            '</ScheduledTasks>'
            $script:Gpos = @(New-TestGpo -Name 'Agents' -Files @{ 'Machine\Preferences\ScheduledTasks\ScheduledTasks.xml' = $xml })
            Test-MtAdsecGpoTaskPreference | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '1 scheduled task' -and $text -match 'Deploy agent' -and $text -match 'Immediate' -and $text -match 'setup\.exe /quiet' -and $text -match 'NT AUTHORITY\\System' -and $text -notmatch 'Gone'
            }
        }

        It 'passes when no GPO sets a task' {
            $script:Gpos = @(New-TestGpo -Name 'Empty')
            Test-MtAdsecGpoTaskPreference | Should -BeTrue
        }

        It 'reports Investigate when a task file cannot be parsed and nothing else is found' {
            $script:Gpos = @(New-TestGpo -Name 'Broken' -Files @{ 'User\Preferences\ScheduledTasks\ScheduledTasks.xml' = '<ScheduledTasks><TaskV2' })
            Test-MtAdsecGpoTaskPreference | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Broken' -and $Result -match 'ScheduledTasks\.xml' }
        }
    }

    Context 'ADSEC.6007 scripts' {
        BeforeEach {
            $script:Writer = [pscustomobject]@{ Path = ''; Status = 'Read'; Writers = @(); Error = $null }
            Mock Get-AdsecPathWriter { $script:Writer.Path = $Path; $script:Writer }
            $script:Scripts = "[Startup]`r`n0CmdLine=\\fs01\scripts\start.cmd`r`n0Parameters="
        }

        It 'fails for a startup script others can change' {
            $script:Writer.Writers = @([pscustomobject]@{ Sid = "$script:DomainSid-513"; Rights = @('Write (file)') })
            $script:Critical = @{}
            $gpo = New-TestGpo -Name 'Startup' -Files @{ 'Machine\Scripts\scripts.ini' = $script:Scripts }
            $script:Critical[$gpo.Guid.ToLowerInvariant()] = 'Domain Controllers OU'
            $script:Gpos = @($gpo)
            Test-MtAdsecGpoScriptPath | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'start\.cmd' -and $text -match "name-of-$script:DomainSid-513" -and $text -match 'Write \(file\)' -and $text -match 'Domain Controllers OU' }
        }

        It 'fails for a script on a server name that does not resolve' {
            $script:Writer.Status = 'HostNotFound'
            $script:Gpos = @(New-TestGpo -Name 'Logon' -Files @{ 'User\Scripts\psscripts.ini' = "[Logon]`r`n0CmdLine=\\oldfs\x.ps1`r`n0Parameters=" })
            Test-MtAdsecGpoScriptPath | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'PowerShell Logon' -and $Result -match 'does not resolve' }
        }

        It 'passes when the script can be changed only by Tier 0' {
            $script:Gpos = @(New-TestGpo -Name 'Startup' -Files @{ 'Machine\Scripts\scripts.ini' = $script:Scripts })
            Test-MtAdsecGpoScriptPath | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'None of the 1 script' }
        }

        It 'reports Investigate when the script server cannot be reached' {
            $script:Writer.Status = 'Unreachable'; $script:Writer.Error = 'The network path was not found.'
            $script:Gpos = @(New-TestGpo -Name 'Startup' -Files @{ 'Machine\Scripts\scripts.ini' = $script:Scripts })
            Test-MtAdsecGpoScriptPath | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'network path was not found' }
        }
    }

    Context 'ADSEC.6008 shortcuts' {
        It 'fails for a shortcut whose target others can change, and skips web links' {
            Mock Get-AdsecPathWriter { [pscustomobject]@{ Path = $Path; Status = 'Read'; Writers = @([pscustomobject]@{ Sid = 'S-1-5-11'; Rights = @('Full control (file)') }); Error = $null } }
            $xml = '<?xml version="1.0" encoding="utf-8"?><Shortcuts clsid="{872ECB34-B2EC-401b-A585-D32574AA90EE}">' +
            '<Shortcut clsid="{4F2F7C55-2790-433e-8127-0739D1CFA327}" name="Tool"><Properties action="U" targetType="FILESYSTEM" targetPath="\\fs01\apps\tool.exe" shortcutPath="%DesktopDir%\Tool"/></Shortcut>' +
            '<Shortcut clsid="{4F2F7C55-2790-433e-8127-0739D1CFA327}" name="Intranet"><Properties action="U" targetType="URL" targetPath="http://intranet" shortcutPath="%DesktopDir%\Intranet"/></Shortcut>' +
            '</Shortcuts>'
            $script:Gpos = @(New-TestGpo -Name 'Desktop' -Files @{ 'User\Preferences\Shortcuts\Shortcuts.xml' = $xml })
            Test-MtAdsecGpoShortcutTarget | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 problem' -and $Result -match 'tool\.exe' -and $Result -notmatch 'intranet' }
            Should -Invoke Get-AdsecPathWriter -Times 1 -Exactly
        }
    }

    Context 'ADSEC.6009 LLMNR' {
        It 'fails for a GPO that turns LLMNR on' {
            $script:Gpos = @(New-TestGpo -Name 'Legacy' -Files @{ 'Machine\Registry.pol' = (New-TestRegistryPol -Entries @(@{ Key = 'Software\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 4; Value = 1 })) })
            Test-MtAdsecGpoLlmnr | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Legacy' -and $Result -match 'Administrative Templates' -and $Result -match 'No GPO that was read turns LLMNR off' }
        }

        It 'passes without a note when a GPO turns LLMNR off' {
            $script:Gpos = @(New-TestGpo -Name 'Hardening' -Files @{ 'Machine\Registry.pol' = (New-TestRegistryPol -Entries @(@{ Key = 'Software\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 4; Value = 0 })) })
            Test-MtAdsecGpoLlmnr | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -notmatch 'turns LLMNR off' }
        }

        It 'passes with a note when no GPO sets it' {
            $script:Gpos = @(New-TestGpo -Name 'Empty')
            Test-MtAdsecGpoLlmnr | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'No GPO that was read turns LLMNR off' }
        }

        It 'reports Investigate for a damaged Registry.pol' {
            $script:Gpos = @(New-TestGpo -Name 'Damaged' -Files @{ 'Machine\Registry.pol' = [byte[]](80, 82, 101, 103, 1, 0, 0, 0, 0x41, 0) })
            Test-MtAdsecGpoLlmnr | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Damaged' }
        }
    }

    Context 'ADSEC.6010 reversible encryption' {
        It 'fails for a GPO that turns it on, and says it is the domain policy when linked to the domain' {
            $gpo = New-TestGpo -Name 'Domain Policy' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[System Access]`r`nMinimumPasswordLength = 14`r`nClearTextPassword = 1" }
            $script:Critical = @{ $gpo.Guid.ToLowerInvariant() = 'Domain' }
            $script:Gpos = @($gpo, (New-TestGpo -Name 'Other' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[System Access]`r`nClearTextPassword = 0" }))
            Test-MtAdsecGpoReversibleEncryption | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 Group Policy object' -and $Result -match 'Every domain account' -and $Result -notmatch 'Other' }
        }

        It 'passes when no GPO turns it on' {
            $script:Gpos = @(New-TestGpo -Name 'Empty')
            Test-MtAdsecGpoReversibleEncryption | Should -BeTrue
        }

        It 'reports Investigate when nothing is found but a GPO could not be read, and still fails when something is found' {
            $script:Gpos = @((New-TestGpo -Name 'Empty'), (New-TestGpo -Name 'Hidden' -Unreadable))
            Test-MtAdsecGpoReversibleEncryption | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'Hidden' -and $Result -match 'Access is denied' }

            $script:Gpos = @((New-TestGpo -Name 'Weak' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[System Access]`r`nClearTextPassword = 1" }), (New-TestGpo -Name 'Hidden' -Unreadable))
            Test-MtAdsecGpoReversibleEncryption | Should -BeFalse
        }

        It 'passes when the only GPO found is excluded' {
            $gpo = New-TestGpo -Name 'Weak' -Files @{ 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $script:Template + "[System Access]`r`nClearTextPassword = 1" }
            $script:Gpos = @($gpo)
            Mock Get-MtSetting { @{ 'ADSEC.6010' = @($gpo.Guid) } } -ParameterFilter { $Name -eq 'ADSEC.Exclusions' }
            Test-MtAdsecGpoReversibleEncryption | Should -BeTrue
        }
    }

    Context 'ADSEC.6011 executable changes' {
        BeforeEach {
            Remove-Item -LiteralPath (Join-Path $TestDrive 'sysvol') -Recurse -Force -ErrorAction SilentlyContinue
            $script:Gpos = @(New-TestGpo -Name 'Software' -Files @{ 'Machine\Scripts\Startup\new.cmd' = 'echo'; 'Machine\Scripts\Startup\readme.txt' = 'x'; 'Machine\Scripts\Startup\old.exe' = 'x' })
            $old = (Get-Date).AddDays(-200)
            foreach ($name in 'old.exe') {
                $item = Get-Item -LiteralPath (Join-Path $script:Gpos[0].FileSysPath "Machine\Scripts\Startup\$name")
                $item.CreationTime = $old; $item.LastWriteTime = $old
            }
            $script:Root = Split-Path (Split-Path $script:Gpos[0].FileSysPath -Parent) -Parent
            New-Item -ItemType Directory -Path (Join-Path $script:Root 'scripts') -Force | Out-Null
        }

        It 'lists recently changed programs and scripts with their GPO, and skips other files' {
            Set-Content -LiteralPath (Join-Path $script:Root 'scripts\logon.vbs') -Value 'x'
            Test-MtAdsecSysvolExecutableChange | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter {
                $text = ConvertFrom-TestMarkdown $Result
                $text -match '2 program' -and $text -match 'new\.cmd' -and $text -match 'scripts\\logon\.vbs' -and $text -match '\| Software \|' -and $text -notmatch 'old\.exe' -and $text -notmatch 'readme'
            }
        }

        It 'passes when nothing changed in the window' {
            $item = Get-Item -LiteralPath (Join-Path $script:Gpos[0].FileSysPath 'Machine\Scripts\Startup\new.cmd')
            $item.CreationTime = (Get-Date).AddDays(-100); $item.LastWriteTime = (Get-Date).AddDays(-100)
            Test-MtAdsecSysvolExecutableChange | Should -BeTrue
        }

        It 'reports Investigate when no GPO folder could be read' {
            $script:Gpos = @(New-TestGpo -Name 'Hidden' -Unreadable)
            Test-MtAdsecSysvolExecutableChange | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Investigate -and $Result -match 'SYSVOL could not be read' }
        }
    }
}

Describe 'Group Policy: 6012, 6013, 6014, 6015, 6016, 6017, 6018' -Skip:(-not $IsWindows) {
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

    Context '6012 sign-in rights on domain controllers' {
        It 'lists a non-Tier 0 group allowed to sign in on the Domain Controllers OU, and ignores Enterprise Domain Controllers' {
            $gpo = New-TestGpo -Name 'DC Policy' -Files @{ $script:Inf = $script:Template + "[Privilege Rights]`r`nSeInteractiveLogonRight = *S-1-5-32-544,*S-1-5-9,*$script:DomainSid-513" }
            $script:Gpos = @($gpo); $script:Critical = @{ $gpo.Guid.ToLowerInvariant() = 'Domain Controllers OU' }
            Test-MtAdsecGpoDcLogonRight | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match "name-of-$script:DomainSid-513" -and $Result -notmatch 'S-1-5-9' }
        }

        It 'ignores a domain-linked right that a Domain Controllers OU GPO also sets, and unlinked GPOs' {
            $dc = New-TestGpo -Name 'DC Policy' -Files @{ $script:Inf = $script:Template + "[Privilege Rights]`r`nSeInteractiveLogonRight = *S-1-5-32-544" }
            $domain = New-TestGpo -Name 'Workstations' -Files @{ $script:Inf = $script:Template + "[Privilege Rights]`r`nSeInteractiveLogonRight = *S-1-5-32-545" }
            $other = New-TestGpo -Name 'Kiosk' -Files @{ $script:Inf = $script:Template + "[Privilege Rights]`r`nSeRemoteInteractiveLogonRight = *S-1-1-0" }
            $script:Gpos = @($dc, $domain, $other)
            $script:Critical = @{ $dc.Guid.ToLowerInvariant() = 'Domain Controllers OU'; $domain.Guid.ToLowerInvariant() = 'Domain' }
            Test-MtAdsecGpoDcLogonRight | Should -BeTrue
        }
    }

    Context '6013 broad groups in local groups' {
        It 'finds Domain Users in Administrators through Restricted Groups and Authenticated Users in Remote Desktop Users through preferences' {
            $groups = '<?xml version="1.0" encoding="utf-8"?><Groups><Group name="Remote Desktop Users (built-in)"><Properties action="U" groupSid="S-1-5-32-555" groupName="Remote Desktop Users (built-in)"><Members><Member name="NT AUTHORITY\Authenticated Users" action="ADD" sid="S-1-5-11"/><Member name="LAB\Helpdesk" action="ADD" sid="S-1-5-21-1-2-3-1105"/></Members></Properties></Group></Groups>'
            $script:Gpos = @(New-TestGpo -Name 'Local admins' -Files @{
                    $script:Inf                                = $script:Template + "[Group Membership]`r`n*S-1-5-32-544__Members = *$script:DomainSid-513,*$script:DomainSid-512"
                    'Machine\Preferences\Groups\Groups.xml' = $groups
                })
            Test-MtAdsecGpoBroadLocalGroup | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 Group Policy setting' -and $Result -match 'Authenticated Users' -and $Result -notmatch 'Helpdesk' }
        }

        It 'passes when only administrator groups are added' {
            $script:Gpos = @(New-TestGpo -Name 'Local admins' -Files @{ $script:Inf = $script:Template + "[Group Membership]`r`n*S-1-5-32-544__Members = *$script:DomainSid-512" })
            Test-MtAdsecGpoBroadLocalGroup | Should -BeTrue
        }
    }

    Context '6014 GPO file permissions' {
        It 'lists a principal that can write a GPO file, once per GPO' {
            $gpo = New-TestGpo -Name 'Servers' -Files @{ $script:Inf = $script:Template }
            $script:Gpos = @($gpo)
            $script:File = Join-Path $gpo.FileSysPath $script:Inf
            Mock Get-Acl { New-TestFileSecurity -Directory -Allow @{ 'S-1-5-11' = 'ReadAndExecute' } }
            Mock Get-Acl { New-TestFileSecurity -Allow @{ "$script:DomainSid-1105" = 'Modify' } } -ParameterFilter { $LiteralPath -eq $script:File }
            Test-MtAdsecGpoFilePermission | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 principal' -and $Result -match "name-of-$script:DomainSid-1105 \| Write" -and $Result -match 'GptTmpl.inf' }
        }

        It 'passes when only Tier 0 can change the files' {
            $script:Gpos = @(New-TestGpo -Name 'Servers' -Files @{ $script:Inf = $script:Template })
            Mock Get-Acl { New-TestFileSecurity -Allow @{ 'S-1-5-11' = 'ReadAndExecute'; 'S-1-5-32-544' = 'FullControl' } }
            Test-MtAdsecGpoFilePermission | Should -BeTrue
        }
    }

    Context '6015 deployed files and software' {
        It 'lists a package on a server outside the forest and a file copy source others can change' {
            $files = '<?xml version="1.0" encoding="utf-8"?><Files><File name="tool.exe"><Properties action="U" fromPath="\\fs1.lab.test\deploy\tool.exe" targetPath="C:\Tools\tool.exe"/></File></Files>'
            $gpo = New-TestGpo -Name 'Software' -Files @{ 'Machine\Preferences\Files\Files.xml' = $files }
            $script:Gpos = @($gpo)
            Mock Invoke-AdsecLdapSearch { New-TestEntry "CN={P1},CN=Packages,CN=Class Store,CN=Machine,$($gpo.DistinguishedName)" @{ displayName = 'Agent'; msiFileList = @('0:\\files.partner.example\apps\agent.msi') } } -ParameterFilter { $Filter -eq '(objectClass=packageRegistration)' }
            Mock Get-AdsecPathWriter { [pscustomobject]@{ Path = $Path; Status = 'Unreachable'; Writers = @(); Error = 'Access is denied.' } }
            Mock Get-AdsecPathWriter { [pscustomobject]@{ Path = $Path; Status = 'Read'; Writers = @([pscustomobject]@{ Sid = "$script:DomainSid-1105"; Rights = @('Write (file)') }); Error = $null } } -ParameterFilter { $Path -like '\\fs1*' }
            Test-MtAdsecGpoDeployedFile | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match 'Administrators of partner.example' -and $text -match 'outside this forest' -and $text -match "name-of-$script:DomainSid-1105" -and $text -match 'File copy \(Computer\): C:\\Tools\\tool.exe' }
        }

        It 'passes when nothing is deployed' {
            $script:Gpos = @(New-TestGpo -Name 'Empty')
            Mock Invoke-AdsecLdapSearch { }
            Test-MtAdsecGpoDeployedFile | Should -BeTrue
        }
    }

    Context '6016 user logon scripts' {
        BeforeEach {
            Mock Get-AdsecTier0Account { [pscustomobject]@{ sAMAccountName = 'admin'; Sid = "$script:DomainSid-500" } }
            Mock Invoke-AdsecLdapSearch {
                New-TestEntry 'CN=admin,DC=lab,DC=test' @{ sAMAccountName = 'admin'; scriptPath = 'logon.cmd'; objectSid = "$script:DomainSid-500" }
                New-TestEntry 'CN=bob,DC=lab,DC=test' @{ sAMAccountName = 'bob'; scriptPath = 'logon.cmd'; objectSid = "$script:DomainSid-1200" }
            }
            Mock Get-Acl { New-TestFileSecurity -Directory -Allow @{ 'S-1-5-11' = 'ReadAndExecute' } }
        }

        It 'lists a writable script with the Tier 0 users who run it' {
            Mock Get-AdsecPathWriter { [pscustomobject]@{ Path = $Path; Status = 'Read'; Writers = @([pscustomobject]@{ Sid = "$script:DomainSid-1105"; Rights = @('Write (file)') }); Error = $null } }
            Test-MtAdsecLogonScriptPermission | Should -BeFalse
            Should -Invoke Get-AdsecPathWriter -Times 1 -ParameterFilter { $Path -eq '\\dc01.lab.test\NETLOGON\logon.cmd' }
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'admin, bob \| admin \|' }
        }

        It 'lists a non-Tier 0 owner of the NETLOGON folder' {
            Mock Get-AdsecPathWriter { [pscustomobject]@{ Path = $Path; Status = 'Read'; Writers = @(); Error = $null } }
            Mock Get-Acl { New-TestFileSecurity -Directory -Owner "$script:DomainSid-1105" }
            Test-MtAdsecLogonScriptPermission | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '\(NETLOGON folder\)' -and $text -match 'Owner' }
        }
    }

    Context '6017 weakened security options' {
        It 'flags weak values, and the domain controller settings only in GPOs that apply to domain controllers' {
            $values = "[Registry Values]`r`nMACHINE\System\CurrentControlSet\Control\Lsa\LimitBlankPasswordUse=4,0`r`nMACHINE\System\CurrentControlSet\Control\Lsa\LmCompatibilityLevel=4,3`r`nMACHINE\System\CurrentControlSet\Control\Lsa\SubmitControl=4,1`r`nMACHINE\System\CurrentControlSet\Services\LDAP\LDAPClientIntegrity=4,1`r`n[System Access]`r`nLSAAnonymousNameLookup = 1"
            $member = New-TestGpo -Name 'Members' -Files @{ $script:Inf = $script:Template + $values }
            $dc = New-TestGpo -Name 'DCs' -Files @{ $script:Inf = $script:Template + $values }
            $script:Gpos = @($member, $dc); $script:Critical = @{ $dc.Guid.ToLowerInvariant() = 'Domain Controllers OU' }
            Test-MtAdsecGpoWeakSecurityOption | Should -BeFalse
            # Members: blank passwords and anonymous lookup (2). DCs: those plus LM level 3 and SubmitControl (4).
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '6 security option' -and $Result -notmatch 'LDAP client signing' }
        }

        It 'flags a hardened UNC path rule that turns off mutual authentication' {
            $pol = New-TestRegistryPol -Entries @(@{ Key = 'Software\Policies\Microsoft\Windows\NetworkProvider\HardenedPaths'; Name = '\\*\SYSVOL'; Type = 1; Value = 'RequireMutualAuthentication=0, RequireIntegrity=1' })
            $script:Gpos = @(New-TestGpo -Name 'Old' -Files @{ 'Machine\Registry.pol' = $pol })
            Test-MtAdsecGpoWeakSecurityOption | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Hardened UNC Paths' }
        }

        It 'passes for CIS values' {
            $script:Gpos = @(New-TestGpo -Name 'Good' -Files @{ $script:Inf = $script:Template + "[Registry Values]`r`nMACHINE\System\CurrentControlSet\Control\Lsa\LmCompatibilityLevel=4,5`r`nMACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\MaximumPasswordAge=4,30" })
            Test-MtAdsecGpoWeakSecurityOption | Should -BeTrue
        }
    }

    Context '6018 WSUS' {
        It 'flags an HTTP update server and user proxy fallback' {
            $pol = New-TestRegistryPol -Entries @(
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'WUServer'; Type = 1; Value = 'http://wsus.lab.test:8530' }
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'SetProxyBehaviorForUpdateDetection'; Type = 4; Value = 1 }
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate\AU'; Name = 'UseWUServer'; Type = 4; Value = 1 })
            $script:Gpos = @(New-TestGpo -Name 'Updates' -Files @{ 'Machine\Registry.pol' = $pol })
            Test-MtAdsecGpoWsusHttp | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '2 Group Policy setting' -and $Result -match 'plain HTTP' }
        }

        It 'passes for HTTPS, and for HTTP when the GPO turns the intranet server off' {
            $pol = New-TestRegistryPol -Entries @(
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'WUServer'; Type = 1; Value = 'https://wsus.lab.test:8531' })
            $off = New-TestRegistryPol -Entries @(
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'WUServer'; Type = 1; Value = 'http://old:8530' }
                @{ Key = 'Software\Policies\Microsoft\Windows\WindowsUpdate\AU'; Name = 'UseWUServer'; Type = 4; Value = 0 })
            $script:Gpos = @((New-TestGpo -Name 'Updates' -Files @{ 'Machine\Registry.pol' = $pol }), (New-TestGpo -Name 'Old' -Files @{ 'Machine\Registry.pol' = $off }))
            Test-MtAdsecGpoWsusHttp | Should -BeTrue
        }
    }
}

Describe 'Group Policy: 6019' -Skip:(-not $IsWindows) {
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

    Context '6019 domain controller audit policy' {
        BeforeEach {
            $header = 'Machine Name,Policy Target,Subcategory,Subcategory GUID,Inclusion Setting,Exclusion Setting,Setting Value'
            $subcategories = [ordered]@{
                'Credential Validation' = '0CCE923F'; 'Kerberos Authentication Service' = '0CCE9242'; 'Kerberos Service Ticket Operations' = '0CCE9240'
                'Computer Account Management' = '0CCE9236'; 'Distribution Group Management' = '0CCE9238'; 'Other Account Management Events' = '0CCE923A'
                'Security Group Management' = '0CCE9237'; 'User Account Management' = '0CCE9235'; 'Directory Service Access' = '0CCE923B'
                'Directory Service Changes' = '0CCE923C'; 'Security System Extension' = '0CCE9211'
            }
            $all = @($header) + @($subcategories.Keys | ForEach-Object { ",System,Audit $_,{$($subcategories[$_])-69AE-11D9-BED3-505054503030},Success and Failure,,3" })
            $weak = @($header, ',System,Audit Directory Service Access,{0CCE923B-69AE-11D9-BED3-505054503030},Failure,,2')
            $template = "[Unicode]`r`nUnicode=yes`r`n[Registry Values]`r`nMACHINE\System\CurrentControlSet\Control\Lsa\SCENoApplyLegacyAuditPolicy=4,1`r`n[Version]`r`nsignature=`"`$CHICAGO`$`"`r`nRevision=1"
            $script:DomainGpo = New-TestGpo -Name 'Domain audit' -Files @{ 'Machine\Microsoft\Windows NT\Audit\audit.csv' = ($all -join "`r`n"); 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' = $template }
            $script:DcGpo = New-TestGpo -Name 'DC audit' -Files @{ 'Machine\Microsoft\Windows NT\Audit\audit.csv' = ($weak -join "`r`n") }
            Mock Get-AdsecSysvolPolicy { $script:DomainGpo; $script:DcGpo }
            $script:Order = @(
                [pscustomobject]@{ Guid = $script:DcGpo.Guid.ToLowerInvariant(); Scope = 'Domain Controllers OU'; Enforced = $false; ComputerDisabled = $false }
                [pscustomobject]@{ Guid = $script:DomainGpo.Guid.ToLowerInvariant(); Scope = 'Domain'; Enforced = $false; ComputerDisabled = $false }
            )
            Mock Get-AdsecDcGpoOrder { $script:Order }
        }

        It 'uses the GPO with the highest precedence and requires the stricter of CIS and MDI' {
            Test-MtAdsecDcAuditPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $text = ConvertFrom-TestMarkdown $Result; $text -match '1 audit setting' -and $text -match 'Directory Service Access \| Failure \| DC audit \(Domain Controllers OU\) \| Success and Failure \| CIS 17\.4\.1 \(Failure\); MDI' }
        }

        It 'passes when the winning settings meet both and the force option is on' {
            $script:Order = @($script:Order[1])
            Test-MtAdsecDcAuditPolicy | Should -BeTrue
        }

        It 'ignores a GPO whose computer settings are turned off' {
            $script:Order[0].ComputerDisabled = $true
            Test-MtAdsecDcAuditPolicy | Should -BeTrue
        }

        It 'fails when the force option is not set by Group Policy' {
            $script:DomainGpo = New-TestGpo -Name 'Domain audit' -Files @{ 'Machine\Microsoft\Windows NT\Audit\audit.csv' = ($all -join "`r`n") }
            $script:Order = @([pscustomobject]@{ Guid = $script:DomainGpo.Guid.ToLowerInvariant(); Scope = 'Domain'; Enforced = $false; ComputerDisabled = $false })
            Test-MtAdsecDcAuditPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '1 audit setting' -and $Result -match 'Force audit policy subcategory settings.*\| Not set by Group Policy \|.*\| Enabled \| CIS 2\.3\.2\.1' }
        }

        It 'lists every requirement when no GPO sets the audit policy' {
            $script:Order = @()
            Test-MtAdsecDcAuditPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match '12 audit setting' -and $Result -match 'Security System Extension \| Not set by Group Policy' }
        }

        It 'fails and names a GPO it could not read' {
            $script:DomainGpo = New-TestGpo -Name 'Domain audit' -Unreadable
            $script:Order = @([pscustomobject]@{ Guid = $script:DomainGpo.Guid.ToLowerInvariant(); Scope = 'Domain'; Enforced = $false; ComputerDisabled = $false })
            Test-MtAdsecDcAuditPolicy | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ParameterFilter { $Result -match 'Domain audit' }
        }
    }
}
