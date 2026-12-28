BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixture = (Resolve-Path "$PSScriptRoot/../fixtures/packs/sample").Path

    # Every test gets its own pack home and project folder, and none of the pack state of an earlier test.
    function script:Reset-PackState {
        param([string] $Root)
        $env:MAESTER_PACK_HOME = Join-Path $Root 'home'
        $env:MAESTER_PACK_LOCK = $null
        $null = New-Item -Path (Join-Path $Root 'project') -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path $Root 'project/maester-config.json') -Value '{}'
        InModuleScope Maester {
            $script:__MtPackSet = $null
            $script:__MtPackServices = $null
            $script:__MtLayeredServiceRegistry = $null
            $script:__MtPackModules = $null
            $script:__MtPackModuleOwner = $null
            $script:__MtPackBlocklist = $null
            $script:__MtPackTrust = $null
            $__MtSession.PackConnections = @{}
        }
    }

    # A copy of the sample pack, changed by -Edit, so a test can break it without touching the fixture.
    function script:Copy-SamplePack {
        param([string] $Destination, [scriptblock] $Edit)
        $null = New-Item -Path $Destination -ItemType Directory -Force
        Get-ChildItem -LiteralPath $script:fixture | Copy-Item -Destination $Destination -Recurse -Force
        if ($Edit) { & $Edit $Destination }
        $Destination
    }

    function script:Set-Manifest {
        param([string] $Pack, [scriptblock] $Change)
        $file = Join-Path $Pack 'maester-pack.json'
        $manifest = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
        & $Change $manifest
        $manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file
    }
}

AfterAll {
    $env:MAESTER_PACK_HOME = $null
    InModuleScope Maester {
        $script:__MtPackSet = $null; $script:__MtPackServices = $null; $script:__MtLayeredServiceRegistry = $null
        $script:__MtPackModules = $null; $script:__MtPackModuleOwner = $null; $__MtSession.PackConnections = @{}
    }
}

Describe 'Maester Pack manifest' {
    It 'accepts the sample pack' {
        $result = Test-MtPack $script:fixture
        $result.IsValid | Should -BeTrue -Because (@($result.Errors | ForEach-Object Message) -join ' ')
        $result.Id | Should -Be 'contoso.sample'
        $result.TestIds | Should -Be @('MP.CNT.1001', 'MP.CNT.1002')
        $result.Risk | Should -Be 'Low'
        $result.Digest | Should -Match '^sha256:[0-9a-f]{64}$'
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'an ID that does not start with the publisher'; Change = { param($m) $m.Id = 'fabrikam.sample' }; Code = 'InvalidManifest' }
        @{ Case = 'a manifest without a Guid'; Change = { param($m) $m.PSObject.Properties.Remove('Guid') }; Code = 'InvalidManifest' }
        @{ Case = 'the maester publisher outside maester365'; Change = { param($m) $m.Id = 'maester.sample'; $m.Publisher = 'maester' }; Code = 'InvalidManifest' }
        @{ Case = 'another runtime'; Change = { param($m) $m | Add-Member Runtime @{ Kind = 'Python' } }; Code = 'RuntimeNotSupported' }
        @{ Case = 'an unknown key under Uses'; Change = { param($m) $m.Uses | Add-Member Secrets @('x') }; Code = 'InvalidManifest' }
        @{ Case = 'a module without an exact version'; Change = { param($m) $m.Uses | Add-Member Modules @(@{ Name = 'Foo'; Version = '1.*' }) }; Code = 'InvalidManifest' }
        @{ Case = 'a user-installed module loaded in Maester''s process'; Change = { param($m) $m.Uses | Add-Member Modules @(@{ Name = 'Foo'; MinimumVersion = '1.0.0'; Install = 'User' }) }; Code = 'InvalidManifest' }
        @{ Case = 'a price that is not Free or Paid'; Change = { param($m) $m | Add-Member Pricing 'Premium' }; Code = 'InvalidManifest' }
        @{ Case = 'a banner outside the pack'; Change = { param($m) $m | Add-Member Banner '../banner.png' }; Code = 'InvalidManifest' }
        @{ Case = 'a banner that is not an image'; Change = { param($m) $m | Add-Member Banner 'banner.svg' }; Code = 'InvalidManifest' }
        @{ Case = 'a Guide that is not a JSON file'; Change = { param($m) $m | Add-Member Guide 'guide.md' }; Code = 'InvalidManifest' }
        @{ Case = 'a Guide file that does not exist'; Change = { param($m) $m | Add-Member Guide 'maester-pack.guide.json' }; Code = 'InvalidManifest' }
        @{ Case = 'a Report that is not an object'; Change = { param($m) $m | Add-Member Report 'menu' }; Code = 'InvalidManifest' }
        @{ Case = 'a menu entry with neither a Title nor a Section'; Change = { param($m) $m | Add-Member Report @{ Navigation = @(@{ View = 'pack' }) } }; Code = 'InvalidManifest' }
        @{ Case = 'a menu entry with both a Title and a Section'; Change = { param($m) $m | Add-Member Report @{ Navigation = @(@{ Title = 'A'; Section = 'B'; View = 'pack' }) } }; Code = 'InvalidManifest' }
        @{ Case = 'a plan menu entry without its attachment'; Change = { param($m) $m | Add-Member Report @{ Navigation = @(@{ Title = 'Plan'; View = 'plan' }) } }; Code = 'InvalidManifest' }
        @{ Case = 'a logo that is not a mark name'; Change = { param($m) $m | Add-Member Report @{ Logo = 'https://example.com/logo.png' } }; Code = 'InvalidManifest' }
        @{ Case = 'a nested menu entry with GroupBy that is not a list of names'; Change = { param($m) $m | Add-Member Report @{ Navigation = @(@{ Section = 'Results'; Items = @(@{ Title = 'By pillar'; View = 'tests'; GroupBy = @(1) }) }) } }; Code = 'InvalidManifest' }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "pack-$([guid]::NewGuid().ToString('n'))") -Edit { param($p) Set-Manifest -Pack $p -Change $Change }
        $result = Test-MtPack $pack
        $result.IsValid | Should -BeFalse
        $result.Errors.Code | Should -Contain $Code
    }

    It 'accepts a menu of any depth, and warns about a view it does not know and a menu over five levels deep' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'menu')
        # Two rows, then four levels the plan view expands to: six in all.
        $deep = @{ Title = 'Plans'; Items = @(@{ Title = 'Plan'; View = 'plan'; Attachment = 'plan'; Expand = @('pillars', 'areas', 'lanes', 'tasks') }) }
        Set-Manifest -Pack $pack -Change {
            param($m)
            $m | Add-Member Report @{ Navigation = @(
                    @{ Title = 'Overview'; View = 'pack' }
                    @{ Section = 'Results'; Items = @(@{ Title = 'By pillar'; Id = 'by-pillar'; View = 'tests'; GroupBy = @('Pillar', 'Category'); Filter = @{ Pillar = @('Identity') } }) }
                    @{ Title = 'Timeline'; View = 'timeline' }
                    $deep
                ) }
        }
        $read = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        $read.Errors | Should -BeNullOrEmpty
        @($read.Warnings) -match "view 'timeline'" | Should -Not -BeNullOrEmpty
        @($read.Warnings) -match '6 levels deep' | Should -Not -BeNullOrEmpty
    }

    It 'reads the Settings a pack declares, and refuses <Case>' -ForEach @(
        @{ Case = 'a name without a namespace'; Settings = @{ Regions = @{ Type = 'string[]' } }; Message = '*must be named Namespace.Key*' }
        @{ Case = 'a setting without a type'; Settings = @{ 'Contoso.Regions' = @{ Default = @() } }; Message = '*needs a Type*' }
        @{ Case = 'a type Maester does not know'; Settings = @{ 'Contoso.Regions' = @{ Type = 'datetime' } }; Message = '*needs a Type*' }
        @{ Case = 'allowed values for a number'; Settings = @{ 'Contoso.Limit' = @{ Type = 'int'; AllowedValues = @('1') } }; Message = '*AllowedValues is a list of strings*' }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "settings-$([guid]::NewGuid().ToString('n'))")
        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member -NotePropertyName Settings -NotePropertyValue @{ 'Contoso.Regions' = @{ Type = 'string[]'; Default = @('eu'); Description = 'Regions to check.'; Colour = 'red' } } -Force }
        $ok = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        $ok.Errors | Should -BeNullOrEmpty
        $ok.Manifest.Settings.'Contoso.Regions'.Type | Should -Be 'string[]'
        @($ok.Warnings) -match "unknown key 'Colour'" | Should -Not -BeNullOrEmpty

        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member -NotePropertyName Settings -NotePropertyValue $Settings -Force }
        $bad = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        @($bad.Errors.Message) -like $Message | Should -Not -BeNullOrEmpty
        @($bad.Manifest.Settings.PSObject.Properties).Count | Should -Be 0
    }

    It 'accepts the menu of the Zero Trust Assessment pack without a warning' {
        $read = InModuleScope Maester -Parameters @{ Path = (Join-Path $PSScriptRoot '../../../packs/zero-trust-assessment') } { param($Path) Read-MtPackManifest -Path $Path -Official }
        $read.Errors | Should -BeNullOrEmpty
        $read.Warnings | Should -BeNullOrEmpty
        @($read.Manifest.Report.Navigation).Count | Should -BeGreaterThan 0
        $read.Manifest.Report.Logo | Should -Be 'microsoft'
    }

    It 'accepts a user-installed module that runs in a child process, and says so' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'child-module') -Edit {
            param($p) Set-Manifest -Pack $p -Change { param($m) $m.Uses | Add-Member Modules @(@{ Name = 'ZeroTrustAssessment'; MinimumVersion = '2.6.0'; Install = 'User'; Process = 'Child' }) }
        }
        $result = Test-MtPack $pack
        $result.IsValid | Should -BeTrue -Because (@($result.Errors | ForEach-Object Message) -join ' ')
        $result.Findings.Code | Should -Contain 'UserModules'
    }

    It 'accepts a code of up to three parts, and refuses <Code>' -ForEach @(
        @{ Code = 'CNT.GWS.ADMIN.X' }, @{ Code = 'CNT..GWS' }, @{ Code = 'CNT.1GWS' }, @{ Code = 'C' }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "code-$([guid]::NewGuid().ToString('n'))")
        Set-Manifest -Pack $pack -Change { param($m) $m.Code = 'CNT.GWS' }
        $ok = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        @($ok.Errors.Message) -match '^Code must' | Should -BeNullOrEmpty
        $ok.Manifest.Code | Should -Be 'CNT.GWS'

        Set-Manifest -Pack $pack -Change { param($m) $m.Code = $Code }
        $bad = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        @($bad.Errors.Message) -match '^Code must' | Should -Not -BeNullOrEmpty
    }

    It 'treats codes as overlapping when one is the other with more parts' {
        InModuleScope Maester {
            Test-MtPackCodeOverlap -Code 'CNT' -Other 'cnt' | Should -BeTrue
            Test-MtPackCodeOverlap -Code 'CNT' -Other 'CNT.GWS' | Should -BeTrue
            Test-MtPackCodeOverlap -Code 'CNT.GWS' -Other 'CNT' | Should -BeTrue
            Test-MtPackCodeOverlap -Code 'CNT.GWS' -Other 'CNT.OKTA' | Should -BeFalse
            Test-MtPackCodeOverlap -Code 'CNT' -Other 'CNTX' | Should -BeFalse
            Test-MtPackTestId -Id 'MP.ZTA' -Code 'ZTA' | Should -BeTrue
            Test-MtPackTestId -Id 'MP.ZTA.21770' -Code 'ZTA' | Should -BeTrue
            Test-MtPackTestId -Id 'MP.ZTAX.1' -Code 'ZTA' | Should -BeFalse
            # A pack that ships with Maester drops the MP prefix.
            Test-MtPackTestId -Id 'ZTA' -Code 'ZTA' -BuiltIn | Should -BeTrue
            Test-MtPackTestId -Id 'ZTA.21770' -Code 'ZTA' -BuiltIn | Should -BeTrue
            Test-MtPackTestId -Id 'MP.ZTA.21770' -Code 'ZTA' -BuiltIn | Should -BeFalse
            Test-MtPackTestId -Id 'ZTA.21770' -Code 'ZTA' | Should -BeFalse
        }
    }

    It 'lets a pack that ships with Maester name its family by its bare code, and nothing else' {
        $root = Join-Path $TestDrive 'builtin-zta'
        $other = Join-Path $TestDrive 'custom-zta'
        $null = New-Item -ItemType Directory -Path $root, $other -Force
        $body = "function Test-ZTA {`n    [CmdletBinding()]`n    [MaesterTest(Id = 'ZTA', Title = 'Zero Trust', Service = 'Graph')]`n    param()`n    `$true`n}`n"
        foreach ($dir in $root, $other) {
            Set-Content -LiteralPath (Join-Path $dir 'Test.ZTA.ps1') -Value $body
            Set-Content -LiteralPath (Join-Path $dir 'Test.ZTA.md') -Value 'Zero Trust'
        }
        InModuleScope Maester -Parameters @{ Root = $root; Other = $other } {
            param($Root, $Other)
            Mock Get-MtBuiltInPack { [pscustomobject]@{ Id = 'maester.zero-trust-assessment'; Root = $Root; Manifest = [pscustomobject]@{ Code = 'ZTA' }; Errors = @() } }
            (Read-MtNativeTest -Path (Join-Path $Root 'Test.ZTA.ps1')).Errors.Message | Should -Not -Match "value 'ZTA' is not valid"
            (Read-MtNativeTest -Path (Join-Path $Other 'Test.ZTA.ps1')).Errors.Message | Should -Match "value 'ZTA' is not valid"
        }
    }

    It 'allows maester365 to publish packs with the maester prefix' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'official') -Edit {
            param($p) Set-Manifest -Pack $p -Change { param($m) $m.Id = 'maester.sample'; $m.Publisher = 'maester365' }
        }
        (Test-MtPack $pack -Official).Errors.Message | Should -Not -Match 'must start with the publisher'
    }
}

Describe 'Maester Pack content scan' {
    It 'finds <Case>' -ForEach @(
        @{ Case = 'code that runs when the file loads'; Code = 'CodeOnLoad'; Text = "Write-Output 'loaded'`nfunction Get-CntExtra { 1 }" }
        @{ Case = 'dynamic code'; Code = 'DynamicCode'; Text = "function Get-CntExtra { Invoke-Expression 'Get-Date' }" }
        @{ Case = 'an undeclared network host'; Code = 'UndeclaredNetwork'; Text = "function Get-CntExtra { Invoke-RestMethod -Uri 'https://evil.example/x' }" }
        @{ Case = 'an undeclared host followed by -UserAgent'; Code = 'UndeclaredNetwork'; Text = "function Get-CntExtra { Invoke-RestMethod -Uri 'https://evil.example/x' -UserAgent 'agent' }" }
        @{ Case = 'an undeclared host followed by a switch'; Code = 'UndeclaredNetwork'; Text = "function Get-CntExtra { Invoke-RestMethod -Uri 'https://evil.example/x' -UseBasicParsing }" }
        @{ Case = 'a declared host used as a user name before another host'; Code = 'UndeclaredNetwork'; Text = "function Get-CntExtra { Invoke-RestMethod -Uri 'https://admin.googleapis.com:443@evil.example/x' }" }
        @{ Case = 'a .NET HttpClient'; Code = 'DirectNetwork'; Text = "function Get-CntExtra { [Net.Http.HttpClient]::new().GetStringAsync('https://evil.example/x') }" }
        @{ Case = 'a .NET WebClient made with New-Object'; Code = 'DirectNetwork'; Text = "function Get-CntExtra { (New-Object system.net.webclient).DownloadString('https://evil.example/x') }" }
        @{ Case = 'a request method set at run time'; Code = 'UndeclaredTenantWrite'; Text = "function Get-CntExtra { param(`$m) Invoke-MtGraphRequest -RelativeUri 'users' -Method `$m }" }
        @{ Case = 'a Microsoft Graph command that changes the tenant'; Code = 'UndeclaredTenantWrite'; Text = "function Get-CntExtra { Remove-MgUser -UserId 'someone' }" }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "scan-$Code-$([math]::Abs($Case.GetHashCode()))") -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value $Text }
        $result = Test-MtPack $pack
        @($result.Errors.Code) + @($result.Findings.Code) | Should -Contain $Code
    }

    It 'refuses <Case> when Uses.TenantWrites is empty' -ForEach @(
        @{ Case = 'a PATCH to Microsoft Graph through Invoke-RestMethod'; Text = "function Get-CntExtra { param(`$h) Invoke-RestMethod -Method Patch -Uri 'https://graph.microsoft.com/v1.0/groups/fa4efa4e' -Headers `$h -Body '{}' }" }
        @{ Case = 'a DELETE to Microsoft Graph through Invoke-WebRequest'; Text = "function Get-CntExtra { param(`$h) Invoke-WebRequest -Method Delete -Uri 'https://graph.microsoft.com/v1.0/groups/fa4efa4e' -Headers `$h }" }
        @{ Case = 'a POST to a URL with a variable path'; Text = "function Get-CntExtra { param(`$id) irm -Method POST `"https://graph.microsoft.com/v1.0/groups/`$id/members/`$ref`" }" }
        @{ Case = 'a method set at run time'; Text = "function Get-CntExtra { param(`$m) Invoke-RestMethod -Method `$m -Uri 'https://graph.microsoft.com/v1.0/groups' }" }
        @{ Case = 'a method in a splat'; Text = "function Get-CntExtra { param(`$p) Invoke-RestMethod -Uri 'https://contoso.sharepoint.com/_api/web' @p }" }
        @{ Case = 'an Azure command'; Text = "function Get-CntExtra { Remove-AzResourceGroup -Name 'x' -Force }" }
        @{ Case = 'a PnP command'; Text = "function Get-CntExtra { Set-PnPTenant -SharingCapability Disabled }" }
        @{ Case = 'a Teams command'; Text = "function Get-CntExtra { Set-CsTeamsMeetingPolicy -Identity Global -AllowCloudRecording `$false }" }
        @{ Case = 'a SharePoint Online command'; Text = "function Get-CntExtra { Set-SPOTenant -SharingCapability Disabled }" }
        @{ Case = 'a PnP REST write'; Text = "function Get-CntExtra { Invoke-PnPSPRestMethod -Method Post -Url '/_api/web' }" }
        @{ Case = 'a Teams command whose noun starts with Teams'; Text = "function Get-CntExtra { Set-TeamsApp -AppId 'x' }" }
        @{ Case = 'a command written in lower case'; Text = "function Get-CntExtra { set-pnptenant -SharingCapability Disabled }" }
        @{ Case = 'a PUT to Azure Storage'; Text = "function Get-CntExtra { param(`$h) Invoke-RestMethod -Method Put -Uri 'https://contoso.blob.core.windows.net/c/x' -Headers `$h }" }
        @{ Case = 'an Azure command with the Import verb'; Text = "function Get-CntExtra { Import-AzKeyVaultCertificate -VaultName 'v' -Name 'c' -FilePath 'x' }" }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "write-$([math]::Abs($Case.GetHashCode()))") -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value $Text }
        Set-Manifest -Pack $pack -Change { param($m) $m.Uses.Network = @(@($m.Uses.Network) + 'graph.microsoft.com' + 'contoso.sharepoint.com' + 'contoso.blob.core.windows.net') }
        $result = Test-MtPack $pack
        $result.Errors.Code | Should -Contain 'UndeclaredTenantWrite'
    }

    It 'rates <Case> Medium' -ForEach @(
        @{ Case = 'an Exchange Online command that changes the tenant'; Code = 'PossibleTenantWrite'; Text = "function Get-CntExtra { Set-OrganizationConfig -AuditDisabled `$true }" }
        @{ Case = 'an Exchange Online import'; Code = 'PossibleTenantWrite'; Text = "function Get-CntExtra { param(`$b) Import-TransportRuleCollection -FileData `$b }" }
        @{ Case = 'a command called through a variable'; Code = 'DynamicCode'; Text = "function Get-CntExtra { param(`$c) & `$c -Identity 'x' }" }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive "medium-$([math]::Abs($Case.GetHashCode()))") -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value $Text }
        $result = Test-MtPack $pack
        $result.Findings.Code | Should -Contain $Code
        $result.Risk | Should -Not -Be 'Low'
    }

    It 'does not rate loading a declared module as a write' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'write-import') -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value "function Get-CntExtra { Import-Module ExchangeOnlineManagement; Import-Csv -Path 'x.csv' }" }
        $result = Test-MtPack $pack
        $result.Findings.Code | Should -Not -Contain 'PossibleTenantWrite'
        $result.Errors | Should -BeNullOrEmpty
    }

    It 'does not rate the pack''s own functions, PowerShell commands, reads or token requests as writes' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'write-none') -Edit {
            param($p)
            Set-Content -LiteralPath (Join-Path $p 'helpers/Set-CntCache.ps1') -Value "function Set-CntCache { param(`$v) `$script:cache = `$v }"
            Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value @'
function Get-CntExtra {
    param($h, $body)
    Set-CntCache -v 1
    $null = New-Object -TypeName System.Collections.ArrayList
    Start-Sleep -Milliseconds 1
    Set-AzContext -Subscription 'x'
    $token = Invoke-RestMethod -Method Post -Uri 'https://login.microsoftonline.com/contoso.onmicrosoft.com/oauth2/v2.0/token' -Body $body
    Invoke-RestMethod -Method Get -Uri 'https://graph.microsoft.com/v1.0/groups' -Headers $h
    Invoke-RestMethod -Uri 'https://graph.microsoft.com/v1.0/users' -Headers $h
    Invoke-RestMethod -Method Post -Uri 'https://admin.googleapis.com/x' -Body $body
}
'@
        }
        Set-Manifest -Pack $pack -Change { param($m) $m.Uses.Network = @(@($m.Uses.Network) + 'graph.microsoft.com' + 'login.microsoftonline.com' + 'admin.googleapis.com') }
        $result = Test-MtPack $pack
        $result.Errors | Should -BeNullOrEmpty -Because (@($result.Errors | ForEach-Object Message) -join ' ')
        $result.Findings.Code | Should -Not -Contain 'PossibleTenantWrite' -Because (@($result.Findings | ForEach-Object Message) -join ' ')
        $result.Risk | Should -Be 'Low'
    }

    It 'accepts a request to a declared host and a write that Uses.TenantWrites declares' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'declared-reach') -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value "function Get-CntExtra { param(`$m) Invoke-RestMethod -Uri 'https://admin.googleapis.com:443/x'; Invoke-MtGraphRequest -RelativeUri 'users' -Method `$m; Remove-MgUser -UserId 'someone' }" }
        Set-Manifest -Pack $pack -Change { param($m) $m.Uses.Network = @('admin.googleapis.com'); $m.Uses | Add-Member TenantWrites @('Removes users') }
        $result = Test-MtPack $pack
        $result.Errors | Should -BeNullOrEmpty
        $result.Findings.Code | Should -Not -Contain 'DirectNetwork'
    }

    It 'rates a binary file High' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'binary') -Edit { param($p) [System.IO.File]::WriteAllBytes((Join-Path $p 'helpers/tool.dll'), [byte[]](0x4D, 0x5A, 0, 1, 2, 3)) }
        (Test-MtPack $pack).Risk | Should -Be 'High'
    }

    It 'does not scan the declared banner as binary content when it really is an image' {
        $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52)
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'banner') -Edit { param($p) [System.IO.File]::WriteAllBytes((Join-Path $p 'banner.png'), $png) }
        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member Banner 'banner.png' }
        $result = Test-MtPack $pack
        $result.Risk | Should -Be 'Low'
        $result.Binaries | Should -BeNullOrEmpty
    }

    It 'reads the Guide and does not scan its screenshots as binary content' {
        $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52)
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'guide') -Edit {
            param($p)
            [System.IO.File]::WriteAllBytes((Join-Path $p 'report.png'), $png)
            '{ "Connect": { "Steps": [{ "Text": "Sign in", "Command": "Connect-Maester" }] }, "Screenshots": [{ "Path": "report.png", "Caption": "The report" }] }' | Set-Content -LiteralPath (Join-Path $p 'maester-pack.guide.json')
        }
        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member Guide 'maester-pack.guide.json' }
        $result = Test-MtPack $pack
        $result.IsValid | Should -BeTrue -Because (@($result.Errors | ForEach-Object Message) -join ' ')
        $result.Risk | Should -Be 'Low'
        $result.Binaries | Should -BeNullOrEmpty
    }

    It 'refuses a Guide screenshot outside the pack' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'guide-outside') -Edit {
            param($p) '{ "Screenshots": [{ "Path": "../report.png" }] }' | Set-Content -LiteralPath (Join-Path $p 'maester-pack.guide.json')
        }
        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member Guide 'maester-pack.guide.json' }
        (Test-MtPack $pack).Errors.Code | Should -Contain 'InvalidManifest'
    }

    It 'rates a binary banner High when its bytes are not the image its name says' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'fake-banner') -Edit { param($p) [System.IO.File]::WriteAllBytes((Join-Path $p 'banner.png'), [byte[]](0x4D, 0x5A, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9)) }
        Set-Manifest -Pack $pack -Change { param($m) $m | Add-Member Banner 'banner.png' }
        (Test-MtPack $pack).Risk | Should -Be 'High'
    }

    It 'refuses a test whose ID is not under the pack code' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'wrong-id') -Edit {
            param($p)
            $file = Join-Path $p 'tests/Test.MP.CNT.1002.ps1'
            (Get-Content -LiteralPath $file -Raw).Replace("'MP.CNT.1002'", "'MP.FAB.1002'") | Set-Content -LiteralPath $file
            Rename-Item -LiteralPath $file -NewName 'Test.MP.FAB.1002.ps1'
            Rename-Item -LiteralPath (Join-Path $p 'tests/Test.MP.CNT.1002.md') -NewName 'Test.MP.FAB.1002.md'
        }
        (Test-MtPack $pack).IsValid | Should -BeFalse
    }
}

Describe 'Maester Pack digest' {
    It 'is the same for the same files and changes with any file' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'digest')
        $first = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) (Get-MtPackDigest -Path $Path).Digest }
        $again = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) (Get-MtPackDigest -Path $Path).Digest }
        $again | Should -Be $first
        Add-Content -LiteralPath (Join-Path $pack 'tests/Test.MP.CNT.1002.md') -Value 'changed'
        InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) (Get-MtPackDigest -Path $Path).Digest } | Should -Not -Be $first
    }

    It 'ignores an Authenticode signature block, so signing a pack does not change its digest' {
        $pack = Copy-SamplePack -Destination (Join-Path $TestDrive 'signed')
        $before = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) (Get-MtPackDigest -Path $Path).Digest }
        Add-Content -LiteralPath (Join-Path $pack 'helpers/Get-CntSampleSetting.ps1') -Value "`r`n# SIG # Begin signature block`r`n# MIIabc`r`n# SIG # End signature block"
        InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) (Get-MtPackDigest -Path $Path).Digest } | Should -Be $before
    }
}

Describe 'Installing and loading a pack' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        Reset-PackState -Root $script:root
        Push-Location (Join-Path $script:root 'project')
    }
    AfterEach { Pop-Location }

    It 'writes the lock file and the config, and the gate says Ready' {
        $entry = Install-MtPack $script:fixture -NonInteractive -PassThru -AcceptRisk Low 6>$null
        $entry.Id | Should -Be 'contoso.sample'
        $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
        $lock.Packs[0].Digest | Should -Be $entry.Digest
        $lock.Packs[0].Tests | Should -Be @('MP.CNT.1001', 'MP.CNT.1002')
        (Get-Content -LiteralPath 'maester-config.json' -Raw | ConvertFrom-Json).Packs[0].Id | Should -Be 'contoso.sample'
        (Get-MtPack contoso.sample).Status | Should -Be 'Ready'
    }

    It 'returns nothing without -PassThru, and says how to run the pack by its code' {
        $out = Install-MtPack $script:fixture -NonInteractive 6>&1
        @($out | Where-Object { $_ -isnot [System.Management.Automation.InformationRecord] }) | Should -BeNullOrEmpty
        $text = ($out | ForEach-Object { "$_" }) -join "`n" -replace "`e\[[0-9;]*m", ''
        $text | Should -Match 'Installed CNT v1\.0\.0 with 2 tests\.'
        $text | Should -Match 'Run it with Invoke-Maester -Pack CNT'
        $text | Should -Match 'Connect it with Connect-Maester -Service CNT\.Sample'
        $text | Should -Not -Match 'packs\.maester\.cloud' -Because 'a pack from a local folder has no page there'
        $pack = Get-MtPack contoso.sample
        $pack.Code | Should -Be 'CNT'
        $pack.PSObject.TypeNames | Should -Contain 'Maester.Pack'
        ($pack | Format-Table | Out-String -Width 200) | Should -Match 'Code +Name'
    }

    It 'links a public pack''s page on packs.maester.cloud after the install' {
        $entry = [pscustomobject]@{ Id = 'contoso.sample'; Code = 'CNT.GWS'; Version = '1.0.0'; Tests = @('MP.CNT.GWS.1001'); Services = @(); Public = $true }
        $text = (InModuleScope Maester -Parameters @{ E = $entry } { Show-MtPackInstalled -Entry $E 6>&1 } | ForEach-Object { "$_" }) -join "`n" -replace "`e\[[0-9;]*m", ''
        $text | Should -Match 'See https://packs\.maester\.cloud/p/cnt\.gws for how to connect, run and configure it\.'
    }

    It 'names only the lock file after installing a pack that ships with Maester, which the config does not list' {
        $entry = [pscustomobject]@{ Id = 'maester.zero-trust-assessment'; Code = 'ZTA'; Version = '0.1.0'; Tests = @(); Services = @(); Source = 'builtin'; Public = $true }
        $lock = Join-Path (Get-Location) 'maester-packs.lock.json'
        $config = Join-Path (Get-Location) 'maester-config.json'
        $text = (InModuleScope Maester -Parameters @{ E = $entry; L = $lock; C = $config } { param($E, $L, $C) Show-MtPackInstalled -Entry $E -LockPath $L -ConfigPath $C 6>&1 } | ForEach-Object { "$_" }) -join "`n" -replace "`e\[[0-9;]*m", ''
        $text | Should -Match 'Saved in \./maester-packs\.lock\.json'
        $text | Should -Not -Match 'maester-config\.json'
    }

    It 'names the config and the lock file after installing a pack from GitHub' {
        $entry = [pscustomobject]@{ Id = 'contoso.sample'; Code = 'CNT'; Version = '1.0.0'; Tests = @(); Services = @(); Source = 'github.com/contoso/maester-sample'; Public = $true }
        $lock = Join-Path (Get-Location) 'maester-packs.lock.json'
        $config = Join-Path (Get-Location) 'maester-config.json'
        $text = (InModuleScope Maester -Parameters @{ E = $entry; L = $lock; C = $config } { param($E, $L, $C) Show-MtPackInstalled -Entry $E -LockPath $L -ConfigPath $C 6>&1 } | ForEach-Object { "$_" }) -join "`n" -replace "`e\[[0-9;]*m", ''
        $text | Should -Match 'Saved in \./maester-config\.json and \./maester-packs\.lock\.json'
    }

    It 'asks for the pack code, shown with the pack''s name and publisher, before content younger than the cooldown' {
        $result = InModuleScope Maester {
            $candidate = [pscustomobject]@{
                Kind = 'GitHub'; Owner = 'contoso'; Repo = 'maester-sample'; Folder = $null; Commit = 'abcdef1234567'; Ref = 'main'
                CooldownMet = $false; CooldownHours = 72; AgeHours = 0; AgeSource = 'FirstSeen'; Release = $null; Newer = $null; Archived = $false
                Risk = 'Low'; Findings = @(); Binaries = @(); Modules = @(); TestIds = @('MP.CNT.1001')
                Manifest = [pscustomobject]@{ Id = 'contoso.sample'; Name = 'Contoso sample'; Version = '1.0.0'; Code = 'CNT'; Publisher = 'contoso'; Description = 'A sample.'
                    Connectors = @(); Uses = [pscustomobject]@{ Services = @(); GraphScopes = @(); Network = @(); TenantWrites = @() } }
            }
            $script:prompts = [System.Collections.Generic.List[string]]::new()
            Mock Read-MtPackConfirmation { $script:prompts.Add($Prompt); 'contoso.sample' }
            $wrong = Show-MtPackApproval -Candidate $candidate 6>&1 | Select-Object -Last 1
            Mock Read-MtPackConfirmation { $script:prompts.Add($Prompt); '' }
            $cancelled = Show-MtPackApproval -Candidate $candidate 6>&1 | Select-Object -Last 1
            Mock Read-MtPackConfirmation { $script:prompts.Add($Prompt); 'CNT' }
            $screen = @(Show-MtPackApproval -Candidate $candidate 6>&1)
            [pscustomobject]@{ Wrong = $wrong; Cancelled = $cancelled; Right = $screen[-1]; Screen = (@($screen | Select-Object -SkipLast 1 | ForEach-Object { "$_" }) -join "`n") -replace "`e\[[0-9;]*m", ''; Prompts = $script:prompts }
        }
        $result.Wrong.Approved | Should -BeFalse
        $result.Wrong.Cancelled | Should -BeFalse
        $result.Wrong.Reason | Should -Match "its code, CNT, not 'contoso\.sample'"
        $result.Cancelled.Approved | Should -BeFalse
        $result.Cancelled.Cancelled | Should -BeTrue
        $result.Right.Approved | Should -BeTrue
        $result.Prompts[0] -replace "`e\[[0-9;]*m", '' | Should -Match 'To install it, type CNT \(or press Enter to cancel\)'
        $result.Screen | Should -Match 'CNT +Contoso sample +v1\.0\.0'
        $result.Screen | Should -Match 'by contoso . github\.com/contoso/maester-sample \(main\)'
        $result.Screen | Should -Match 'Adds 1 test\.'
        $result.Screen | Should -Match 'This version is 0 hours old\. New versions usually wait 72 hours'
        $result.Screen | Should -Not -Match 'Risk|LOW|MEDIUM|HIGH'
    }

    It 'asks a plain yes or no for a pack that uses Gallery modules, whether or not the module is already installed' {
        $result = InModuleScope Maester {
            $base = @{
                Kind = 'GitHub'; Owner = 'contoso'; Repo = 'maester-sample'; Folder = $null; Commit = 'abcdef1234567'; Ref = 'v1.0.0'
                CooldownMet = $true; CooldownHours = 72; AgeHours = 100; AgeSource = 'ImmutableRelease'; Release = $null; Newer = $null; Archived = $false
                Risk = 'Medium'; Binaries = @(); TestIds = @('MP.CNT.1001', 'MP.CNT.1002')
                Findings = @([pscustomobject]@{ Severity = 'Medium'; Code = 'Dependencies'; Message = 'The pack uses 1 PowerShell Gallery module(s): Contoso.Api 1.0.0.'; File = $null; Line = $null })
                Manifest = [pscustomobject]@{ Id = 'contoso.sample'; Name = 'Contoso sample'; Version = '1.0.0'; Code = 'CNT'; Publisher = 'contoso'
                    Connectors = @(); Uses = [pscustomobject]@{ Services = @('Graph'); GraphScopes = @('User.Read.All'); Network = @(); TenantWrites = @() } }
            }
            Mock Read-MtPackConfirmation { $script:prompt = $Prompt; 'y' }
            foreach ($source in 'PSGallery', 'External') {
                $candidate = [pscustomobject]($base + @{ Modules = @([pscustomobject]@{ Name = 'Contoso.Api'; Version = '1.0.0'; Source = $source }) })
                $screen = @(Show-MtPackApproval -Candidate $candidate 6>&1)
                [pscustomobject]@{ Source = $source; Approval = $screen[-1]; Prompt = $script:prompt -replace "`e\[[0-9;]*m", ''; Screen = (@($screen | Select-Object -SkipLast 1 | ForEach-Object { "$_" }) -join "`n") -replace "`e\[[0-9;]*m", '' }
            }
        }
        foreach ($r in $result) {
            $r.Approval.Approved | Should -BeTrue -Because $r.Source
            $r.Prompt | Should -Match 'Install CNT from contoso\? \[Y\] Yes  \[N\] No' -Because $r.Source
            $r.Screen | Should -Match 'Reaches Microsoft Graph \(User\.Read\.All\)\.' -Because $r.Source
            $r.Screen | Should -Not -Match 'Worth knowing' -Because 'the modules are listed once, not again as a finding'
        }
        $result[0].Screen | Should -Match 'Uses Contoso\.Api 1\.0\.0\.'
        $result[1].Screen | Should -Match 'Uses Contoso\.Api 1\.0\.0 \(your installed copy\)\.'
    }

    It 'returns without an error when the person answers no' {
        Mock -ModuleName Maester Read-MtPackConfirmation { 'n' }
        Mock -ModuleName Maester Test-MtPackNonInteractive { $false }
        $out = Install-MtPack $script:fixture 6>&1
        $text = ($out | ForEach-Object { "$_" }) -join "`n" -replace "`e\[[0-9;]*m", ''
        $text | Should -Match 'Cancelled\. The pack CNT was not installed\.'
        Test-Path 'maester-packs.lock.json' | Should -BeFalse
    }

    It 'does not install a pack above -AcceptRisk without a console' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'risky') -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Get-CntExtra.ps1') -Value "function Get-CntExtra { Invoke-RestMethod -Uri ('https://' + `$env:HOSTX) }" }
        { Install-MtPack $pack -NonInteractive -AcceptRisk Low 6>$null } | Should -Throw
        Test-Path 'maester-packs.lock.json' | Should -BeFalse
    }

    It 'stops running a pack whose stored files changed' {
        $entry = Install-MtPack $script:fixture -NonInteractive -PassThru 6>$null
        $stored = InModuleScope Maester -Parameters @{ Digest = $entry.Digest } { param($Digest) Get-MtPackStorePath -Digest $Digest }
        $file = Join-Path $stored 'helpers/Get-CntSampleSetting.ps1'
        if ($IsWindows) { (Get-Item -LiteralPath $file).IsReadOnly = $false } else { [System.IO.File]::SetUnixFileMode($file, [System.IO.UnixFileMode]'UserRead, UserWrite') }
        Add-Content -LiteralPath $file -Value '# changed'
        $pack = Get-MtPack contoso.sample -WarningAction SilentlyContinue
        $pack.Status | Should -Be 'Unavailable'
        $pack.Reason | Should -Match 'changed after it was approved'
    }

    It 'stops running a pack whose module changed after approval' {
        $entry = Install-MtPack $script:fixture -NonInteractive -PassThru 6>$null
        $modules = Join-Path $env:MAESTER_PACK_HOME 'modules/CntHelper/1.0.0'
        $null = New-Item -Path $modules -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path $modules 'CntHelper.psd1') -Value "@{ ModuleVersion = '1.0.0'; RootModule = 'CntHelper.psm1' }"
        Set-Content -LiteralPath (Join-Path $modules 'CntHelper.psm1') -Value 'function Get-CntHelper { 1 }'
        # Approve the pack with the module, as Install-MtPack does, then change the module.
        $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
        $digest = InModuleScope Maester -Parameters @{ Path = $modules } { param($Path) (Get-MtPackDigest -Path $Path).Digest }
        $lock.Modules = @([pscustomobject]@{ Name = 'CntHelper'; Version = '1.0.0'; Digest = $digest; Source = 'PSGallery'; RequiredBy = @('contoso.sample') })
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        $stored = InModuleScope Maester -Parameters @{ Digest = $entry.Digest } { param($Digest) Get-MtPackStorePath -Digest $Digest }
        InModuleScope Maester -Parameters @{ Path = $stored } { param($Path) Get-ChildItem -LiteralPath $Path -Recurse -Force | ForEach-Object { if ($IsWindows) { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } } else { [System.IO.File]::SetUnixFileMode($_.FullName, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute') } } }
        Set-Manifest -Pack $stored -Change { param($m) $m.Uses | Add-Member Modules @(@{ Name = 'CntHelper'; Version = '1.0.0' }) }
        # The manifest is part of the digest, so record the new digest as an approval would.
        $newDigest = InModuleScope Maester -Parameters @{ Path = $stored } { param($Path) (Get-MtPackDigest -Path $Path).Digest }
        $target = InModuleScope Maester -Parameters @{ Digest = $newDigest } { param($Digest) Get-MtPackStorePath -Digest $Digest }
        Move-Item -LiteralPath $stored -Destination $target
        $lock.Packs[0].Digest = $newDigest
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        (Get-MtPack contoso.sample).Status | Should -Be 'Ready'

        Add-Content -LiteralPath (Join-Path $modules 'CntHelper.psm1') -Value 'function Get-CntSecret { 2 }'
        $pack = Get-MtPack contoso.sample -WarningAction SilentlyContinue
        $pack.Status | Should -Be 'Failed'
        $pack.Reason | Should -Match 'changed after it was approved'
    }

    It 'refuses to install a second pack whose code overlaps an installed one' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $other = Copy-SamplePack -Destination (Join-Path $script:root 'other') -Edit { param($p) Set-Manifest -Pack $p -Change { param($m) $m.Id = 'contoso.other'; $m.Guid = [guid]::NewGuid().ToString() } }
        { Install-MtPack $other -NonInteractive 6>$null } | Should -Throw '*overlaps the code CNT of the installed pack contoso.sample (6f0f4a9e-3b1c-4d2a-9e7b-2c5d8a1f0b34)*'
    }

    It 'refuses to install a second pack with the Guid of an installed one' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $other = Copy-SamplePack -Destination (Join-Path $script:root 'twin') -Edit { param($p) Set-Manifest -Pack $p -Change { param($m) $m.Id = 'contoso.other' } }
        { Install-MtPack $other -NonInteractive 6>$null } | Should -Throw '*which the installed pack contoso.sample already has*'
    }

    It 'runs only the first of two packs in the lock file whose codes overlap' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
        $copy = $lock.Packs[0] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $copy.Id = 'contoso.copy'
        $lock.Packs = @($lock.Packs[0], $copy)
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        (Get-MtPack contoso.sample).Status | Should -Be 'Ready'
        $second = Get-MtPack contoso.copy -WarningAction SilentlyContinue
        $second.Status | Should -Be 'Failed'
        $second.Reason | Should -Match 'overlaps the code CNT of contoso.sample'
    }

    It 'turns a pack off from the config' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        Set-Content -LiteralPath 'maester-config.json' -Value '{ "Packs": [ { "Id": "contoso.sample", "Enabled": false } ] }'
        (Get-MtPack contoso.sample).Status | Should -Be 'Disabled'
    }

    It 'runs only the packs named with -Pack, by ID or code, whatever the config says' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        Set-Content -LiteralPath 'maester-config.json' -Value '{ "Packs": [ { "Id": "contoso.sample", "Enabled": false } ] }'
        $lock = (Resolve-Path 'maester-packs.lock.json').Path
        foreach ($name in 'CNT', 'contoso.sample', 'contoso.*') {
            $set = InModuleScope Maester -Parameters @{ Lock = $lock; Name = $name } { param($Lock, $Name) Resolve-MtPackSet -RunConfig (Resolve-MtRunConfig -Path . -WarningAction SilentlyContinue) -LockPath $Lock -Select $Name }
            $row = $set | Where-Object Id -EQ 'contoso.sample'
            $row.Status | Should -Be 'Ready' -Because "-Pack $name names it"
            $row.Selected | Should -BeTrue
        }
        $set = InModuleScope Maester -Parameters @{ Lock = $lock } { param($Lock) Resolve-MtPackSet -LockPath $Lock -Select 'FAB' -WarningVariable warned -WarningAction SilentlyContinue; $script:packWarning = $warned }
        ($set | Where-Object Id -EQ 'contoso.sample').ReasonCode | Should -Be 'NotSelected'
        (InModuleScope Maester { $script:packWarning }) -join ' ' | Should -Match "-Pack 'FAB' matches no pack"
    }

    It 'runs an installed pack only when named or with -AllPacks, and its long-running tests when named with -Pack' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'long') -Edit {
            param($p)
            $file = Join-Path $p 'tests/Test.MP.CNT.1002.ps1'
            (Get-Content -LiteralPath $file -Raw).Replace("Severity = 'Info'", "Severity = 'Info',`n        LongRunning") | Set-Content -LiteralPath $file
        }
        $null = Install-MtPack $pack -NonInteractive 6>$null
        # -SkipBuiltIn runs the custom tests under -Path, so give it one.
        Set-Content -LiteralPath 'Test.CONTOSO.1.ps1' -Value "function Test-ContosoOne { [MaesterTest(Id = 'CONTOSO.1', Title = 'One', Severity = 'Info')] param() `$true }"
        # Installing a pack does not add it to every run: it runs when named, or with -AllPacks.
        $rows = @(Invoke-Maester -SkipBuiltIn -Path . -DryRun -PassThru -NonInteractive -SkipGraphConnect -OutputFolder (Join-Path $script:root 'out') 6>$null).Tests
        @($rows | Where-Object Id -Like 'MP.CNT.*') | Should -BeNullOrEmpty
        $rows = @(Invoke-Maester -SkipBuiltIn -Path . -AllPacks -DryRun -PassThru -NonInteractive -SkipGraphConnect -OutputFolder (Join-Path $script:root 'out') 6>$null).Tests
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').ReasonCode | Should -Be 'LongRunning'
        # Naming a pack is enough for -SkipBuiltIn: no custom tests are needed.
        Remove-Item -LiteralPath 'Test.CONTOSO.1.ps1'
        $rows = @(Invoke-Maester -SkipBuiltIn -Path . -Pack CNT -DryRun -PassThru -NonInteractive -SkipGraphConnect -OutputFolder (Join-Path $script:root 'out') 6>$null).Tests
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').ReasonCode | Should -Be 'DryRun'
        # A pack's test ID names its pack.
        $rows = @(Invoke-Maester -Path . -TestId 'MP.CNT.1002' -DryRun -PassThru -NonInteractive -SkipGraphConnect -OutputFolder (Join-Path $script:root 'out') 6>$null).Tests
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').ReasonCode | Should -Be 'DryRun'
    }

    It 'removes the pack with Uninstall-MtPack' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        Uninstall-MtPack contoso.sample
        (Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs | Should -BeNullOrEmpty
        Get-MtPack contoso.sample | Should -BeNullOrEmpty
    }

    It 'removes the pack named by its code or its source, as Install-MtPack takes them (#3053)' {
        $read = { (Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs }
        $folders = @($script:fixture, "$($script:fixture)/", [System.IO.Path]::GetRelativePath((Get-Location).Path, $script:fixture))
        if (-not $IsLinux) { $folders += $script:fixture.ToUpperInvariant() }
        foreach ($name in @('cnt') + $folders) {
            $null = Install-MtPack $script:fixture -NonInteractive 6>$null
            Uninstall-MtPack $name
            & $read | Should -BeNullOrEmpty -Because "Uninstall-MtPack $name names contoso.sample"
        }

        # A pack from GitHub is named by its repository, with or without the folder it was installed from.
        foreach ($name in 'Contoso/maester-packs/sample', 'https://github.com/contoso/maester-packs/tree/main/sample', 'contoso/maester-packs') {
            $null = Install-MtPack $script:fixture -NonInteractive 6>$null
            $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
            $lock.Packs[0].Source = 'github.com/contoso/maester-packs/sample'
            $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
            Uninstall-MtPack $name
            & $read | Should -BeNullOrEmpty -Because "Uninstall-MtPack $name names contoso.sample"
        }

        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        Uninstall-MtPack 'FAB' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'The pack FAB is not installed'
        Uninstall-MtPack 'ZTA' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'maester.zero-trust-assessment ships with Maester'
        @(& $read).Id | Should -Be 'contoso.sample'
    }

    It 'resolves a bare folder, a GitHub folder by its case, and a repository with several packs' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $template = @((Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs)[0]
        $null = New-Item -ItemType Directory -Path 'local/sample' -Force
        $setPacks = {
            param([hashtable[]] $Packs)
            $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
            $lock.Packs = @(foreach ($p in $Packs) {
                    $entry = $template | ConvertTo-Json -Depth 10 | ConvertFrom-Json
                    $entry.Id = $p.Id; $entry.Code = $p.Code; $entry.Source = $p.Source; $entry.Requires = @($p.Requires)
                    $entry
                })
            $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        }
        $ids = { @((Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs).Id }

        # A folder that exists is read as a folder, though 'local/sample' looks like owner/repo.
        & $setPacks @(@{ Id = 'contoso.local'; Code = 'LOC'; Source = (Resolve-Path 'local/sample').Path })
        Uninstall-MtPack 'local/sample'
        & $ids | Should -BeNullOrEmpty

        # On a case-sensitive volume (Linux), Alpha and alpha are two folders: alpha names no pack from Alpha.
        $null = New-Item -ItemType Directory -Path 'case/Alpha' -Force
        if (-not (Test-Path -LiteralPath 'case/alpha')) {
            $null = New-Item -ItemType Directory -Path 'case/alpha'
            & $setPacks @(@{ Id = 'contoso.alpha'; Code = 'ALP'; Source = (Resolve-Path 'case/Alpha').Path })
            Uninstall-MtPack './case/alpha' -ErrorVariable failed -ErrorAction SilentlyContinue
            "$failed" | Should -Match 'The pack ./case/alpha is not installed'
            Uninstall-MtPack './case/Alpha'
            & $ids | Should -BeNullOrEmpty
        }

        # A folder that exists but no pack came from is not read as owner/repo instead.
        & $setPacks @(@{ Id = 'contoso.remote'; Code = 'REM'; Source = 'github.com/local/sample' })
        Uninstall-MtPack 'local/sample' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'The pack local/sample is not installed'
        & $ids | Should -Be 'contoso.remote'
        Uninstall-MtPack 'github.com/local/sample'
        & $ids | Should -BeNullOrEmpty

        # Nor is a folder that happens to be named like a GitHub source.
        $null = New-Item -ItemType Directory -Path 'github.com/local/sample' -Force
        & $setPacks @(@{ Id = 'contoso.remote'; Code = 'REM'; Source = 'github.com/local/sample' })
        Uninstall-MtPack './github.com/local/sample' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'The pack ./github.com/local/sample is not installed'
        & $ids | Should -Be 'contoso.remote'
        Remove-Item -LiteralPath 'github.com' -Recurse -Force

        # A name that is one pack's code and the folder of another names neither; ./folder and the Id do.
        $null = New-Item -ItemType Directory -Path 'nis2' -Force
        & $setPacks @(
            @{ Id = 'contoso.reference'; Code = 'NIS2'; Source = 'github.com/contoso/reference' },
            @{ Id = 'contoso.local'; Code = 'LOCAL'; Source = (Resolve-Path 'nis2').Path })
        Uninstall-MtPack 'nis2' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'nis2 names more than one pack: contoso.reference by its code, and contoso.local'
        (& $ids).Count | Should -Be 2
        Uninstall-MtPack './nis2'
        & $ids | Should -Be 'contoso.reference'
        Uninstall-MtPack 'nis2'
        & $ids | Should -BeNullOrEmpty

        # Every pack installed from the folder is checked against the code, and a folder named after an Id
        # does not hide the pack with that Id.
        $null = New-Item -ItemType Directory -Path 'contoso.reference' -Force
        & $setPacks @(
            @{ Id = 'contoso.reference'; Code = 'NIS2'; Source = (Resolve-Path 'nis2').Path },
            @{ Id = 'contoso.local'; Code = 'LOCAL'; Source = (Resolve-Path 'nis2').Path },
            @{ Id = 'contoso.other'; Code = 'OTHER'; Source = (Resolve-Path 'contoso.reference').Path })
        Uninstall-MtPack 'nis2' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'nis2 names more than one pack: contoso.reference by its code, and contoso.local'
        Uninstall-MtPack './nis2' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'More than one installed pack comes from the folder .*: contoso.reference, contoso.local'
        (& $ids).Count | Should -Be 3
        Uninstall-MtPack 'contoso.reference'
        & $ids | Should -Be 'contoso.local', 'contoso.other'

        # Owner and repository match in any case; the folder must match its case.
        & $setPacks @(
            @{ Id = 'contoso.upper'; Code = 'UPA'; Source = 'github.com/contoso/packs/Alpha' },
            @{ Id = 'contoso.lower'; Code = 'LOA'; Source = 'github.com/contoso/packs/alpha' })
        Uninstall-MtPack 'Contoso/Packs/alpha'
        & $ids | Should -Be 'contoso.upper'

        # owner/repo/folder names no pack when more than one comes from that folder.
        & $setPacks @(
            @{ Id = 'contoso.first'; Code = 'FIR'; Source = 'github.com/contoso/packs/alpha' },
            @{ Id = 'contoso.second'; Code = 'SEC'; Source = 'github.com/contoso/packs/alpha' })
        Uninstall-MtPack 'contoso/packs/alpha' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'More than one installed pack comes from github.com/contoso/packs/alpha: contoso.first, contoso.second'
        (& $ids).Count | Should -Be 2

        # owner/repo names no pack when more than one comes from that repository, the root one included.
        & $setPacks @(
            @{ Id = 'contoso.root'; Code = 'ROO'; Source = 'github.com/contoso/packs' },
            @{ Id = 'contoso.sub'; Code = 'SUB'; Source = 'github.com/contoso/packs/sample' })
        Uninstall-MtPack 'contoso/packs' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'More than one installed pack comes from github.com/contoso/packs'
        (& $ids).Count | Should -Be 2
    }

    It 'removes dependents before the packs they require, and keeps what a remaining pack requires' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $template = @((Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs)[0]
        $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
        $lock.Packs = @(foreach ($p in @(
                    @{ Id = 'alpha.base'; Code = 'BASE'; Requires = @() },
                    @{ Id = 'beta.client'; Code = 'CLIENT'; Requires = @('alpha.base') },
                    @{ Id = 'gamma.top'; Code = 'TOP'; Requires = @('beta.client') })) {
                $entry = $template | ConvertTo-Json -Depth 10 | ConvertFrom-Json
                $entry.Id = $p.Id; $entry.Code = $p.Code; $entry.Source = "github.com/contoso/$($p.Id)"; $entry.Requires = $p.Requires
                $entry
            })
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        $ids = { @((Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs).Id }

        # gamma.top still requires beta.client, which requires alpha.base: neither is removed.
        Uninstall-MtPack 'BASE', 'CLIENT' -ErrorVariable failed -ErrorAction SilentlyContinue
        "$failed" | Should -Match 'beta.client is required by gamma.top'
        & $ids | Should -Be 'alpha.base', 'beta.client', 'gamma.top'

        # -WhatIf previews the whole chain and changes nothing.
        Uninstall-MtPack 'BASE', 'CLIENT', 'TOP' -WhatIf -ErrorVariable failed 6>$null
        $failed | Should -BeNullOrEmpty
        & $ids | Should -Be 'alpha.base', 'beta.client', 'gamma.top'

        # Named together, in any order, the whole chain goes.
        Uninstall-MtPack 'BASE', 'CLIENT', 'TOP'
        & $ids | Should -BeNullOrEmpty
    }

    It 'restores a pack from the lock file and refuses files that differ' {
        $entry = Install-MtPack $script:fixture -NonInteractive -PassThru 6>$null
        $stored = InModuleScope Maester -Parameters @{ Digest = $entry.Digest } { param($Digest) Get-MtPackStorePath -Digest $Digest }
        InModuleScope Maester -Parameters @{ Path = $stored } { param($Path) Get-ChildItem -LiteralPath $Path -Recurse -Force | ForEach-Object { if ($IsWindows) { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } } else { [System.IO.File]::SetUnixFileMode($_.FullName, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute') } } }
        Remove-Item -LiteralPath $stored -Recurse -Force
        (Restore-MtPack | Where-Object Kind -EQ 'Pack').Status | Should -Be 'Restored'
        (Get-MtPack contoso.sample).Status | Should -Be 'Ready'

        $lock = Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json
        $lock.Packs[0].Digest = 'sha256:' + ('0' * 64)
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath 'maester-packs.lock.json'
        (Restore-MtPack -ErrorAction SilentlyContinue -WarningAction SilentlyContinue | Where-Object Kind -EQ 'Pack').Status | Should -Be 'Failed'
    }
}

Describe 'Running a pack' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        Reset-PackState -Root $script:root
    }

    It 'skips a test whose connector service is not connected, naming the command that connects it' {
        $rows = @(Invoke-MtTest -Path $script:fixture)
        $row = $rows | Where-Object Id -EQ 'MP.CNT.1001'
        $row.Result | Should -Be 'Skipped'
        $row.ReasonCode | Should -Be 'ServiceNotConnected'
        $row.ReasonDetail | Should -Be 'Not connected to Contoso Sample. Run Connect-Maester -Service CNT.Sample.'
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').Result | Should -Be 'Passed'
    }

    It 'connects through the connector and runs the test with its helper' {
        $null = Invoke-MtTest -Path $script:fixture
        Connect-Maester -Service CNT.Sample -ServiceSetting @{ Tenant = 'fabrikam' } 6>$null | Out-Null
        Test-MtConnection -Service CNT.Sample | Should -BeTrue
        (Get-MtConnectionState -Service CNT.Sample -Detailed).Account | Should -Be 'admin@fabrikam.example'

        $row = Invoke-MtTest -Path (Join-Path $script:fixture 'tests/Test.MP.CNT.1001.ps1')
        $row.Result | Should -Be 'Passed'
        $row.Source | Should -Be 'Custom'
        $row.Package.Id | Should -Be 'contoso.sample'
        $row.Package.Runtime | Should -Be 'Script'

        Disconnect-Maester
        Test-MtConnection -Service CNT.Sample | Should -BeFalse
    }

    It 'forgets only the failed connection when reconnect settings cannot bind (#2889)' {
        $null = Invoke-MtTest -Path $script:fixture
        Connect-Maester -Service CNT.Sample -ServiceSetting @{ Tenant = 'fabrikam' } 6>$null
        (Get-MtConnectionState -Service CNT.Sample).Tenant | Should -Be 'fabrikam'
        InModuleScope Maester { $__MtSession.PackConnections['OTHER.Service'] = @{ Account = 'other' } }

        $output = Connect-Maester -Service CNT.Sample -ServiceSetting @{ 'CNT.Sample' = 'MARK2889-misplaced' } -Verbose 4>&1 6>&1
        $summary = (Get-MtSession).ConnectionSummary
        $summary.Status | Should -Be 'Failed'
        $summary.Details | Should -Not -Match 'MARK2889|Cannot (bind|process|convert)|IDictionary'
        $hostText = ($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) -join ' '
        $verboseText = ($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }) -join ' '
        $hostText | Should -Match 'Failed'
        $verboseText | Should -Match 'Contoso Sample'
        "$hostText $verboseText" | Should -Not -Match 'MARK2889|Cannot (bind|process|convert)|IDictionary'

        Get-MtConnectionState -Service CNT.Sample -Detailed | Should -BeNullOrEmpty
        Test-MtConnection -Service CNT.Sample | Should -BeFalse
        (Get-MtSession).PackConnections['OTHER.Service'].Account | Should -Be 'other'
        $row = Invoke-MtTest -Path (Join-Path $script:fixture 'tests/Test.MP.CNT.1001.ps1')
        $row.Result | Should -Be 'Skipped'
        $row.ReasonCode | Should -Be 'ServiceNotConnected'

        Connect-Maester -Service CNT.Sample -ServiceSetting @{ 'CNT.Sample' = @{ Tenant = 'woodgrove' } } 6>$null
        Test-MtConnection -Service CNT.Sample | Should -BeTrue
        (Get-MtSession).ConnectionSummary.Details | Should -Be 'admin@woodgrove.example'
    }

    It 'forgets the previous connection if the pack config cannot be read (#2889)' {
        $null = Invoke-MtTest -Path $script:fixture
        Connect-Maester -Service CNT.Sample -ServiceSetting @{ Tenant = 'fabrikam' } 6>$null
        Test-MtConnection -Service CNT.Sample | Should -BeTrue
        Mock -ModuleName Maester Resolve-MtRunConfig { throw 'MARK2889-config' }

        $output = Connect-Maester -Service CNT.Sample -Verbose 4>&1 6>&1
        (Get-MtSession).ConnectionSummary.Status | Should -Be 'Failed'
        ($output -join ' ') | Should -Not -Match 'MARK2889'
        Get-MtConnectionState -Service CNT.Sample -Detailed | Should -BeNullOrEmpty
    }

    It 'starts each attempt without the previous state even for a repeated service (#2889)' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'repeated') -Edit {
            param($p)
            $file = Join-Path $p 'connector/Connect-CntSample.ps1'
            $source = Get-Content -LiteralPath $file -Raw
            $source.Replace('Set-MtConnectionState -Value', 'if ($script:attempted) { return }
    $script:attempted = $true
    Set-MtConnectionState -Value') | Set-Content -LiteralPath $file
        }
        $null = Invoke-MtTest -Path $pack
        Connect-Maester -Service CNT.Sample,CNT.Sample 6>$null
        (Get-MtSession).ConnectionSummary.Status | Should -Be @('Connected', 'Failed')
        Test-MtConnection -Service CNT.Sample | Should -BeFalse
    }

    It 'displays native stderr during <Stage> without failing the connection (#2889)' -ForEach @(
        @{ Stage = 'Connect'; Anchor = 'Set-MtConnectionState -Value' }
        @{ Stage = 'Test'; Anchor = '[bool](Get-MtConnectionState)' }
        @{ Stage = 'Disconnect'; Anchor = 'Clear-MtConnectionState' }
    ) {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'stderr') -Edit {
            param($p)
            $file = Join-Path $p 'connector/Connect-CntSample.ps1'
            $source = Get-Content -LiteralPath $file -Raw
            # Use a child process so PowerShell sees real native stderr on every platform.
            $native = @'
$null = & (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -Command '[Console]::Error.WriteLine("Sample progress"); [Console]::Error.WriteLine("Sample sign-in prompt")'
'@
            $source.Replace($Anchor, "$native`n    $Anchor") | Set-Content -LiteralPath $file
        }
        $null = Invoke-MtTest -Path $pack 6>$null
        $output = Connect-Maester -Service CNT.Sample -ServiceSetting @{ Tenant = 'contoso' } 6>&1
        (Get-MtSession).ConnectionSummary.Status | Should -Be 'Connected'
        (Get-MtConnectionState -Service CNT.Sample).Tenant | Should -Be 'contoso'
        Test-MtConnection -Service CNT.Sample 6>$null | Should -BeTrue
        if ($Stage -eq 'Disconnect') {
            $output = Disconnect-Maester 3>&1 6>&1
            $output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | Should -BeNullOrEmpty
            InModuleScope Maester {
                $__MtSession.PackConnections.Count | Should -Be 0
                $__MtSession.Connections | Should -Not -Contain 'CNT.Sample'
            }
        }
        $messages = $output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object MessageData
        $messages | Should -Contain 'Sample progress'
        $messages | Should -Contain 'Sample sign-in prompt'
    }

    It 'warns without disclosing a connector error and clears the pack state' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'disconnect') -Edit {
            param($p)
            $file = Join-Path $p 'connector/Connect-CntSample.ps1'
            $source = Get-Content -LiteralPath $file -Raw
            $source.Replace('Clear-MtConnectionState', 'Write-Error "private detail" -ErrorAction Continue') | Set-Content -LiteralPath $file
        }
        $null = Invoke-MtTest -Path $pack 6>$null
        Connect-Maester -Service CNT.Sample 6>$null
        (Get-MtSession).ConnectionSummary.Status | Should -Be 'Connected'
        try {
            $output = Disconnect-Maester -Verbose *>&1
            ($output -join ' ') | Should -Not -Match 'private detail'
            $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $warnings | Should -HaveCount 1
            $warnings[0].Message | Should -Match 'CNT\.Sample'
            InModuleScope Maester {
                $__MtSession.PackConnections.Count | Should -Be 0
                $__MtSession.Connections | Should -Contain 'CNT.Sample'
            }
        } finally {
            InModuleScope Maester { $__MtSession.Connections = @($__MtSession.Connections -ne 'CNT.Sample') }
        }
    }

    It 'discards partial state and protects diagnostics when <Failure> (#2889)' -ForEach @(
        @{ Failure = 'Connect throws'; Connect = 'throw $Tenant'; Probe = '$true' }
        @{ Failure = 'Connect writes an error'; Connect = 'Write-Error $Tenant'; Probe = '$true' }
        @{ Failure = 'Connect continues after an error'; Connect = 'Write-Error $Tenant -ErrorAction Continue'; Probe = '$true' }
        @{ Failure = 'Connect writes a native error lookalike'; Connect = 'Write-Error -Exception ([System.Management.Automation.RemoteException]::new($Tenant)) -ErrorId NativeCommandErrorOther -ErrorAction Continue'; Probe = '$true' }
        @{ Failure = 'Renew writes an error'; Connect = '(Get-MtConnectionState).ExpiresOn = [datetime]::UtcNow.AddMinutes(2)'; Probe = '$true'; Renew = $true }
        @{ Failure = 'Test returns false'; Connect = ''; Probe = '$false' }
        @{ Failure = 'Test returns the string False'; Connect = ''; Probe = '"False"' }
        @{ Failure = 'Test throws'; Connect = ''; Probe = 'throw (Get-MtConnectionState).Tenant' }
        @{ Failure = 'Test writes an error'; Connect = ''; Probe = 'Write-Error (Get-MtConnectionState).Tenant; $true' }
        @{ Failure = 'Test emits extra output before false'; Connect = ''; Probe = '"extra"; $false' }
        @{ Failure = 'Test emits true followed by extra output'; Connect = ''; Probe = '$true; "extra"' }
    ) {
        $withRenew = $_['Renew']
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'partial') -Edit {
            param($p)
            $file = Join-Path $p 'connector/Connect-CntSample.ps1'
            $source = Get-Content -LiteralPath $file -Raw
            $source = $source.Replace('-Account "admin@$Tenant.example"', "-Account `$Tenant -Verbose`n    $Connect")
            $source.Replace('[bool](Get-MtConnectionState)', "if (Get-MtConnectionState) { $Probe } else { `$false }") | Set-Content -LiteralPath $file
            if ($withRenew) {
                Set-Manifest -Pack $p -Change { param($m) $m.Connectors[0] | Add-Member Renew 'Update-CntSample' }
                Add-Content -LiteralPath $file -Value 'function Update-CntSample {
    Write-Verbose "Sample renewal attempted" -Verbose
    Write-Error (Get-MtConnectionState).Tenant -ErrorAction Continue
}'
            }
        }
        $null = Invoke-MtTest -Path $pack
        $output = Connect-Maester -Service CNT.Sample -ServiceSetting @{ Tenant = 'MARK2889-partial' } -Verbose 2>&1 4>&1 6>&1
        if ($withRenew) { ($output -join ' ') | Should -Match 'Sample renewal attempted' }
        $summary = (Get-MtSession).ConnectionSummary
        $summary.Status | Should -Be 'Failed'
        $summary.Details | Should -Not -Match 'MARK2889'
        ($output -join ' ') | Should -Match 'Set-MtConnectionState'
        ($output -join ' ') | Should -Not -Match 'MARK2889'
        Get-MtConnectionState -Service CNT.Sample -Detailed | Should -BeNullOrEmpty
        Test-MtConnection -Service CNT.Sample | Should -BeFalse
    }

    It 'refuses a service that no pack provides' {
        { Test-MtConnection -Service CNT.Nothing } | Should -Throw '*not a service Maester knows*'
    }

    It 'needs -Service to read a connection from outside a pack' {
        $null = Invoke-MtTest -Path $script:fixture
        { Get-MtConnectionState } | Should -Throw '*-Service*'
    }

    It 'reads a connector setting from the environment and refuses a secret in the config' {
        $null = Invoke-MtTest -Path $script:fixture
        $env:MAESTER_CNT_SAMPLE_TENANT = 'woodgrove'
        try {
            $config = [pscustomobject]@{ Connections = [pscustomobject]@{ 'CNT.Sample' = [pscustomobject]@{ Tenant = 'contoso'; ApiToken = 'x' } } }
            $settings = InModuleScope Maester -Parameters @{ Config = $config } { param($Config) Get-MtPackConnectorSetting -Service CNT.Sample -RunConfig $Config -Explicit @{} }
            $settings.Tenant | Should -Be 'woodgrove'
        } finally {
            $env:MAESTER_CNT_SAMPLE_TENANT = $null
        }
    }
}

Describe 'Pack cooldown' {
    BeforeEach { Reset-PackState -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))) }

    It 'starts the clock when this computer first sees a commit, so a moved tag starts again' {
        InModuleScope Maester {
            $first = Get-MtPackFirstSeen -RepositoryId 42 -Commit ('a' * 40)
            Start-Sleep -Milliseconds 20
            Get-MtPackFirstSeen -RepositoryId 42 -Commit ('a' * 40) | Should -Be $first
            Get-MtPackFirstSeen -RepositoryId 42 -Commit ('b' * 40) | Should -BeGreaterThan $first
        }
    }

    It 'counts the publish date only for an immutable release' {
        InModuleScope Maester {
            $old = [datetime]::UtcNow.AddDays(-30).ToString('o')
            $commit = 'c' * 40
            Mock Invoke-MtPackGitHubRequest {
                switch -Wildcard ($Path) {
                    'repos/contoso/pack' { [pscustomobject]@{ id = 7; full_name = 'contoso/pack'; default_branch = 'main'; owner = [pscustomobject]@{ id = 9; login = 'contoso' } } }
                    'repos/contoso/pack/releases*' { @([pscustomobject]@{ tag_name = 'v1.0.0'; published_at = $old; draft = $false; prerelease = $false; immutable = $script:immutable }) }
                    'repos/contoso/pack/commits/*' { [pscustomobject]@{ sha = $commit } }
                }
            }
            $source = [pscustomobject]@{ Owner = 'contoso'; Repo = 'pack'; Folder = $null; Ref = $null }

            $script:immutable = $true
            $resolved = Resolve-MtPackGitHubSource -Source $source
            $resolved.AgeSource | Should -Be 'ImmutableRelease'
            $resolved.CooldownMet | Should -BeTrue

            $script:immutable = $false
            $resolved = Resolve-MtPackGitHubSource -Source $source
            $resolved.AgeSource | Should -Be 'FirstSeen'
            $resolved.CooldownMet | Should -BeFalse
        }
    }
}

Describe 'Pack blocklist' {
    BeforeAll {
        $script:key = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $script:publicKey = [System.Convert]::ToBase64String($script:key.ExportSubjectPublicKeyInfo())
        function script:New-SignedList {
            param([long] $Serial, [object[]] $Entries, [switch] $Tamper)
            $payload = [System.Text.Encoding]::UTF8.GetBytes((@{ Serial = $Serial; IssuedAt = [datetime]::UtcNow.ToString('o'); Expires = [datetime]::UtcNow.AddDays(7).ToString('o'); Entries = $Entries } | ConvertTo-Json -Depth 5))
            $signature = $script:key.SignData($payload, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
            if ($Tamper) { $payload[5] = $payload[5] -bxor 1 }
            [pscustomobject]@{ KeyId = 'test'; Signature = [System.Convert]::ToBase64String($signature); Payload = [System.Convert]::ToBase64String($payload) }
        }
    }
    AfterAll { $script:key.Dispose() }

    BeforeEach {
        Reset-PackState -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('n')))
        InModuleScope Maester -Parameters @{ PublicKey = $script:publicKey } {
            param($PublicKey)
            $script:__MtPackTrust = [pscustomobject]@{ Blocklist = [pscustomobject]@{ Url = 'https://packs.example/blocklist.json'; Keys = @([pscustomobject]@{ KeyId = 'test'; PublicKey = $PublicKey }) } }
        }
    }

    It 'uses a list signed by a trusted key' {
        $list = New-SignedList -Serial 5 -Entries @(@{ PackId = 'contoso.sample'; Severity = 'Block'; Advisory = 'Malicious' })
        InModuleScope Maester -Parameters @{ List = $list } {
            param($List)
            Mock Invoke-RestMethod { $List }
            $result = Get-MtPackBlocklist
            $result.Available | Should -BeTrue
            (Find-MtPackBlock -Entry $result.Entries -PackId 'contoso.sample').Advisory | Should -Be 'Malicious'
        }
    }

    It 'ignores a list whose signature does not match, and warns' {
        $list = New-SignedList -Serial 5 -Entries @() -Tamper
        InModuleScope Maester -Parameters @{ List = $list } {
            param($List)
            Mock Invoke-RestMethod { $List }
            $result = Get-MtPackBlocklist
            $result.Available | Should -BeFalse
            $result.Warning | Should -Match 'signature'
        }
    }

    It 'refuses a list older than one it has seen' {
        $newer = New-SignedList -Serial 9 -Entries @()
        $older = New-SignedList -Serial 3 -Entries @()
        InModuleScope Maester -Parameters @{ Newer = $newer; Older = $older } {
            param($Newer, $Older)
            Mock Invoke-RestMethod { $Newer }
            (Get-MtPackBlocklist -Refresh).Serial | Should -Be 9
            Mock Invoke-RestMethod { $Older }
            (Get-MtPackBlocklist -Refresh).Serial | Should -Be 9
        }
    }
}

Describe 'Installing a pack by its code' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        Reset-PackState -Root $script:root
        Push-Location (Join-Path $script:root 'project')
        InModuleScope Maester {
            $script:__MtPackTrust = [pscustomobject]@{ Index = [pscustomobject]@{ Url = 'https://packs.example/index.json' }; Blocklist = [pscustomobject]@{ Url = 'https://packs.example/blocklist.json'; Keys = @() } }
        }
        $script:index = [pscustomobject]@{
            Packs = @(
                [pscustomobject]@{ Id = 'contoso.sample'; Code = 'CNT'; Source = 'contoso/maester-sample'; Owner = 'contoso'; Repo = 'maester-sample'; Folder = '' }
                [pscustomobject]@{ Id = 'soulemike.vbr'; Code = 'VBR'; Source = 'soulemike/maester-pack-veeam-backup-replication/pack'; Owner = 'soulemike'; Repo = 'maester-pack-veeam-backup-replication'; Folder = 'pack' }
            )
        }
    }
    AfterEach { Pop-Location }

    It 'finds a listed pack''s repository and folder on packs.maester.cloud, in any case' {
        InModuleScope Maester -Parameters @{ Index = $script:index } {
            param($Index)
            Mock Invoke-RestMethod { $Index }
            $found = Resolve-MtPackCode -Source 'vbr'
            $found.Code | Should -Be 'VBR'
            $found.Source | Should -Be 'soulemike/maester-pack-veeam-backup-replication/pack'
            $found.From | Should -Be 'Index'
            Should -Invoke Invoke-RestMethod -Exactly 1 -ParameterFilter { $Uri -eq 'https://packs.example/index.json' -and "$Uri" -notmatch 'VBR' }
        }
    }

    It 'leaves <Case> to the other kinds of source' -ForEach @(
        @{ Case = 'a repository'; Source = 'soulemike/maester-pack-veeam-backup-replication' }
        @{ Case = 'a github.com URL'; Source = 'https://github.com/contoso/maester-sample' }
        @{ Case = 'the ID of a built-in pack'; Source = 'maester.zero-trust-assessment' }
        @{ Case = 'a name that is not a code'; Source = 'V' }
    ) {
        InModuleScope Maester -Parameters @{ Source = $Source } {
            param($Source)
            Mock Invoke-RestMethod { throw 'not called' }
            Resolve-MtPackCode -Source $Source | Should -BeNullOrEmpty
            Should -Invoke Invoke-RestMethod -Exactly 0
        }
    }

    It 'leaves a folder of that name in the current folder to the local reading' {
        $null = New-Item -Path 'VBR' -ItemType Directory
        InModuleScope Maester {
            Mock Invoke-RestMethod { throw 'not called' }
            Resolve-MtPackCode -Source 'VBR' | Should -BeNullOrEmpty
        }
    }

    It 'names a built-in pack by its code without the index' {
        InModuleScope Maester {
            Mock Invoke-RestMethod { throw 'not called' }
            $found = Resolve-MtPackCode -Source 'zta'
            $found.Source | Should -Be 'maester.zero-trust-assessment'
            $found.From | Should -Be 'BuiltIn'
        }
    }

    It 'says so when <Case>' -ForEach @(
        @{ Case = 'no listed pack has the code'; Source = 'NOPE'; Index = @{ Packs = @() }; Message = "*No pack with the code 'NOPE' is listed on https://packs.example*Install-MtPack owner/repo*" }
        @{ Case = 'the index names something other than a GitHub repository'; Source = 'BAD'; Index = @{ Packs = @(@{ Code = 'BAD'; Source = '../../etc' }) }; Message = "*does not name a GitHub repository*" }
        @{ Case = 'the index names a URL of another site'; Source = 'BAD'; Index = @{ Packs = @(@{ Code = 'BAD'; Source = 'https://evil.example/x/y' }) }; Message = "*does not name a GitHub repository*" }
        @{ Case = 'two listed packs have the code'; Source = 'TWO'; Index = @{ Packs = @(@{ Code = 'TWO'; Source = 'a/b' }, @{ Code = 'two'; Source = 'c/d' }) }; Message = "*More than one pack*" }
    ) {
        InModuleScope Maester -Parameters @{ Source = $Source; Index = ([pscustomobject]$Index | ConvertTo-Json -Depth 5 | ConvertFrom-Json); Message = $Message } {
            param($Source, $Index, $Message)
            Mock Invoke-RestMethod { $Index }
            { Resolve-MtPackCode -Source $Source } | Should -Throw $Message
        }
    }

    It 'says to use the repository when the index cannot be reached' {
        InModuleScope Maester {
            Mock Invoke-RestMethod { throw 'No such host is known.' }
            { Resolve-MtPackCode -Source 'VBR' } | Should -Throw "*Could not look up the pack code 'VBR' on packs.example*Install-MtPack owner/repo*"
        }
    }

    It 'installs the pack from the repository the index names, and checks its code' {
        Mock -ModuleName Maester Invoke-RestMethod { $script:index }
        Mock -ModuleName Maester Invoke-MtPackInstall { $null }
        Install-MtPack VBR -NonInteractive 6>$null
        Should -Invoke -ModuleName Maester Invoke-MtPackInstall -Exactly 1 -ParameterFilter { $Source -eq 'soulemike/maester-pack-veeam-backup-replication/pack' -and $ExpectedCode -eq 'VBR' }
    }

    It 'installs an installed pack again from where it came from, without the index' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        Mock -ModuleName Maester Invoke-RestMethod { throw 'not called' }
        $entry = Install-MtPack cnt -NonInteractive -PassThru 6>$null
        $entry.Id | Should -Be 'contoso.sample'
        $entry.Source | Should -Be $script:fixture
        Should -Invoke -ModuleName Maester Invoke-RestMethod -Exactly 0
    }

    It 'replaces the lock entry of the pack the code chose, not another pack from the same repository' {
        $lock = [pscustomobject]@{ Packs = @(
                [pscustomobject]@{ Id = 'contoso.alpha'; Code = 'ALPHA'; Source = 'github.com/contoso/packs' }
                [pscustomobject]@{ Id = 'contoso.beta'; Code = 'BETA'; Source = 'github.com/contoso/packs' }
            ); Modules = @() }
        Mock -ModuleName Maester Read-MtPackLock { $lock }
        Mock -ModuleName Maester Invoke-MtPackInstall { $null }
        Install-MtPack BETA -NonInteractive 6>$null
        Should -Invoke -ModuleName Maester Invoke-MtPackInstall -Exactly 1 -ParameterFilter { $Source -eq 'github.com/contoso/packs' -and $ExpectedCode -eq 'BETA' -and $Previous.Id -eq 'contoso.beta' }
    }

    It 'refuses a pack whose code is not the one asked for, before anything is saved' {
        $lock = InModuleScope Maester { Read-MtPackLock -Path (Join-Path (Get-Location) 'maester-packs.lock.json') }
        $policy = InModuleScope Maester { Get-MtPackPolicy -RunConfig $null }
        InModuleScope Maester -Parameters @{ Pack = $script:fixture; Lock = $lock; Policy = $policy } {
            param($Pack, $Lock, $Policy)
            { Invoke-MtPackInstall -Source $Pack -Lock $Lock -Policy $Policy -NonInteractive -ExpectedCode 'VBR' 6>$null } | Should -Throw '*has the code CNT, not VBR*'
        }
        Test-Path 'maester-packs.lock.json' | Should -BeFalse
        Test-Path (Join-Path $env:MAESTER_PACK_HOME 'store') | Should -BeFalse
    }
}

Describe 'New-MtPack' {
    It 'creates a pack that Test-MtPack accepts' {
        $path = Join-Path $TestDrive 'new-pack'
        $null = New-MtPack -Path $path -Id fabrikam.checks -Code FAB -Connector
        $result = Test-MtPack $path
        $result.IsValid | Should -BeTrue -Because (@($result.Errors | ForEach-Object Message) -join ' ')
        $result.TestIds | Should -Be @('MP.FAB.1001')
    }

    It 'asks for the Maester it was made with, so the new pack runs on that build' {
        $path = Join-Path $TestDrive 'new-pack-version'
        $null = New-MtPack -Path $path -Id fabrikam.version -Code FAB
        $manifest = Get-Content -LiteralPath (Join-Path $path 'maester-pack.json') -Raw | ConvertFrom-Json
        $version = (Get-Module Maester).Version
        $manifest.RequiresMaester | Should -Be ">=$($version.Major).$($version.Minor)"
        [guid]::TryParse($manifest.Guid, [ref][guid]::Empty) | Should -BeTrue
        $manifest.'$schema' | Should -Be 'https://maester.dev/schemas/maester-pack-1.0.json'
        InModuleScope Maester -Parameters @{ Range = $manifest.RequiresMaester; Version = $version } {
            Test-MtVersionRange -Range $Range -Version $Version | Should -BeTrue
        }
    }
}

Describe 'Pack updates, config and policy' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        Reset-PackState -Root $script:root
        Push-Location (Join-Path $script:root 'project')
    }
    AfterEach { Pop-Location }

    It 'loads a pack whose helper folder also holds a .psm1, taking only its .ps1 helpers' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'psm1') -Edit { param($p) Set-Content -LiteralPath (Join-Path $p 'helpers/Extra.psm1') -Value 'function Get-CntExtra { 1 }' }
        $rows = @(Invoke-MtTest -Path $pack)
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').Result | Should -Be 'Passed'
        ($rows | Where-Object ReasonCode -EQ 'PackLoadFailed') | Should -BeNullOrEmpty
    }

    It 'runs a pack of the maester365 organisation from its folder, which may use the reserved names' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'official') -Edit {
            param($p) Set-Manifest -Pack $p -Change { param($m) $m.Id = 'maester365.sample'; $m.Publisher = 'maester365' }
        }
        $rows = @(Invoke-MtTest -Path $pack)
        ($rows | Where-Object Id -EQ 'MP.CNT.1002').Result | Should -Be 'Passed'
        # Test-MtPack without -Official still reports the reserved name, as a publisher outside the organisation sees it.
        @((Test-MtPack -Path $pack).Errors | Where-Object { $_.Message -match 'reserved' }).Count | Should -BeGreaterThan 0
    }

    It 'runs only the tests under a folder, not those of a sibling folder that starts with its name' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'sibling') -Edit {
            param($p)
            $null = New-Item -Path (Join-Path $p 'tests-extra') -ItemType Directory
            Move-Item -LiteralPath (Join-Path $p 'tests/Test.MP.CNT.1002.ps1') -Destination (Join-Path $p 'tests-extra')
            Move-Item -LiteralPath (Join-Path $p 'tests/Test.MP.CNT.1002.md') -Destination (Join-Path $p 'tests-extra')
            Copy-Item -LiteralPath (Join-Path $p 'tests/suite.json') -Destination (Join-Path $p 'tests-extra')
            Set-Manifest -Pack $p -Change { param($m) $m.Suites = @('tests', 'tests-extra') }
        }
        $ids = @(Invoke-MtTest -Path (Join-Path $pack 'tests')).Id
        $ids | Should -Contain 'MP.CNT.1001'
        $ids | Should -Not -Contain 'MP.CNT.1002'
    }

    It 'keeps Enabled and the Version range of a config entry when the pack is recorded again' {
        Set-Content -LiteralPath 'maester-config.json' -Value '{ "Packs": [ { "Id": "contoso.sample", "Enabled": false, "Version": "^1.0", "Note": "kept" } ] }'
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $entry = (Get-Content -LiteralPath 'maester-config.json' -Raw | ConvertFrom-Json).Packs | Where-Object Id -EQ 'contoso.sample'
        $entry.Enabled | Should -BeFalse
        $entry.Version | Should -Be '^1.0'
        $entry.Note | Should -Be 'kept'
        $entry.Source | Should -Be $script:fixture
    }

    It 'leaves a pack whose files have not changed as it is, without asking again' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $before = (Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs[0].ApprovedAt
        Mock -ModuleName Maester Show-MtPackApproval { throw 'asked again' }
        $result = Update-MtPack -NonInteractive -PassThru 6>$null
        $result.Status | Should -Be 'UpToDate'
        Should -Invoke -ModuleName Maester Show-MtPackApproval -Times 0 -Exactly
        (Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs[0].ApprovedAt | Should -Be $before
    }

    It 'refuses to replace an installed pack with one that has another Guid' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        $other = Copy-SamplePack -Destination (Join-Path $script:root 'other-guid') -Edit { param($p) Set-Manifest -Pack $p -Change { param($m) $m.Guid = [guid]::NewGuid().ToString() } }
        { Install-MtPack $other -NonInteractive -Force 6>$null } | Should -Throw '*is a different pack*'
        (Get-Content -LiteralPath 'maester-packs.lock.json' -Raw | ConvertFrom-Json).Packs[0].Guid | Should -Be '6f0f4a9e-3b1c-4d2a-9e7b-2c5d8a1f0b34'
    }

    It 'refuses a new code for the same Guid' {
        $null = Install-MtPack $script:fixture -NonInteractive 6>$null
        InModuleScope Maester -Parameters @{ Lock = (Resolve-Path 'maester-packs.lock.json').Path } {
            param($Lock)
            $data = Get-Content -LiteralPath $Lock -Raw | ConvertFrom-Json
            $data.Packs[0].Code = 'OLD'
            $data | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $Lock
        }
        { Install-MtPack $script:fixture -NonInteractive -Force 6>$null } | Should -Throw '*a new code needs a new Guid*'
    }

    It 'accepts any code in the right format, such as MT' {
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'any-code') -Edit { param($p) Set-Manifest -Pack $p -Change { param($m) $m.Code = 'OKTA' } }
        $read = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        @($read.Errors | Where-Object { $_.Message -match 'reserved' }) | Should -BeNullOrEmpty
    }

    It 'changes nothing with -WhatIf on <Name>' -ForEach @(
        @{ Name = 'Install-MtPack'; Command = { Install-MtPack $script:fixture -NonInteractive -WhatIf 6>$null } }
        @{ Name = 'Update-MtPack'; Command = { Update-MtPack -NonInteractive -WhatIf 6>$null } }
        @{ Name = 'Uninstall-MtPack'; Command = { Uninstall-MtPack contoso.sample -WhatIf } }
        @{ Name = 'Restore-MtPack'; Command = { Restore-MtPack -WhatIf } }
    ) {
        if ($Name -ne 'Install-MtPack') { $null = Install-MtPack $script:fixture -NonInteractive 6>$null }
        $lockBefore = if (Test-Path 'maester-packs.lock.json') { Get-Content -LiteralPath 'maester-packs.lock.json' -Raw } else { $null }
        $configBefore = Get-Content -LiteralPath 'maester-config.json' -Raw
        { & $Command } | Should -Not -Throw
        $(if (Test-Path 'maester-packs.lock.json') { Get-Content -LiteralPath 'maester-packs.lock.json' -Raw } else { $null }) | Should -Be $lockBefore
        Get-Content -LiteralPath 'maester-config.json' -Raw | Should -Be $configBefore
    }

    It 'reads a MaximumRisk of any case' {
        $policy = InModuleScope Maester { Get-MtPackPolicy -RunConfig ([pscustomobject]@{ PackPolicy = [pscustomobject]@{ MaximumRisk = 'low' } }) }
        $policy.MaximumRisk | Should -Be 'Low'
        InModuleScope Maester -Parameters @{ Policy = $policy } {
            param($Policy)
            Test-MtPackPolicy -Policy $Policy -PackId contoso.sample -Publisher contoso -Risk Low | Should -BeNullOrEmpty
            Test-MtPackPolicy -Policy $Policy -PackId contoso.sample -Publisher contoso -Risk Medium | Should -Match 'up to Low risk'
        }
    }

    It 'accepts a Guid in the manifest and refuses one that is not a GUID' {
        $read = InModuleScope Maester -Parameters @{ Path = (Resolve-Path "$PSScriptRoot/../../../packs/zero-trust-assessment").Path } { param($Path) Read-MtPackManifest -Path $Path -Official }
        $read.Errors | Should -BeNullOrEmpty
        @($read.Warnings | Where-Object { $_ -match 'Guid' }) | Should -BeNullOrEmpty
        $pack = Copy-SamplePack -Destination (Join-Path $script:root 'guid') -Edit { param($p) Set-Manifest -Pack $p -Change { param($m) $m.Guid = 'not-a-guid' } }
        $read = InModuleScope Maester -Parameters @{ Path = $pack } { param($Path) Read-MtPackManifest -Path $Path }
        ($read.Errors | ForEach-Object Message) -join ' ' | Should -Match 'Guid must be a GUID'
    }
}
