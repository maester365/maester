<#
.SYNOPSIS
    Records the Show-MtBackup console demo that maester.dev plays: real frames of the backup browser, restoring a fake
    tenant through the real restore engine.

.DESCRIPTION
    Builds a Maester Backup store for a made-up Contoso tenant (three daily snapshots, fake fa4efa4e ids), emulates the
    tenant as it is now with Enable-MtGraphFixture -Mode Emulate, and drives the console browser with scripted key
    presses: browse a backup, compare two, choose a property, plan and run a restore, and write an AI prompt for a type
    without a recipe. Each frame is the browser's own screen buffer (characters and styles), so the demo shows exactly
    what Show-MtBackup draws. The website's ConsoleDemo component plays the JSON this writes.

    Rerun it after a change to how the console looks:

        ./build/backup/Export-MtBackupConsoleDemo.ps1

.PARAMETER OutputPath
    The JSON file to write. Defaults to website/public/demos/backup-console.json.

.PARAMETER Width
    The terminal width in columns.

.PARAMETER Height
    The terminal height in rows.
#>
[CmdletBinding()]
param(
    [string] $OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath '../../website/public/demos/backup-console.json'),
    [int] $Width = 140,
    [int] $Height = 36
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '../..')).Path
Import-Module (Join-Path -Path $repo -ChildPath 'powershell/Maester.psd1') -Force
[Maester.Engine.Backup.Browser.MtBackupBrowserModel]::TimeZone = [System.TimeZoneInfo]::Utc

$tenant = 'fa4efa4e-0000-4000-8000-000000000000'
$work = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("maester-demo-" + [guid]::NewGuid().ToString('n').Substring(0, 8))
$root = Join-Path -Path $work -ChildPath 'store'
$null = New-Item -ItemType Directory -Force -Path $root
$store = [Maester.Engine.Backup.MtBackupStore]::Open($root)
$catalogue = @{}
foreach ($entry in (& (Get-Module Maester) { Get-MtBackupCatalogue })) { $catalogue[[string]$entry.type] = $entry }

function Id([string] $suffix) { 'fa4efa4e-0000-4000-8000-' + $suffix.PadLeft(12, '0') }

# The tenant, day by day. Day 3 is the tenant as it is now: someone switched off the admin MFA policy and let it skip
# a new account, took a break-glass account out of its exclusion group, deleted a named location and rewrote the
# leaver workflow's tasks.
function Get-DemoObjects([int] $Day) {
    $mfa = [ordered]@{
        id = (Id 'c001'); displayName = 'Require MFA for admins'; createdDateTime = '2026-03-02T09:14:00Z'; modifiedDateTime = "2026-12-$(28 + $Day)T07:30:00Z"
        state = $(if ($Day -lt 3) { 'enabled' } else { 'disabled' })
        conditions = [ordered]@{
            clientAppTypes = @('all')
            applications = [ordered]@{ includeApplications = @('All'); excludeApplications = @() }
            users = [ordered]@{
                includeUsers = @(); includeRoles = @('62e90394-69f5-4237-9190-012177145e10', '194ae4cb-b126-40b2-bd5b-6091b380977d')
                excludeUsers = @(if ($Day -ge 3) { Id 'a009' }); excludeGroups = @((Id 'd001'))
            }
        }
        grantControls = [ordered]@{ operator = 'OR'; builtInControls = @('mfa') }
    }
    $legacy = [ordered]@{
        id = (Id 'c002'); displayName = 'Block legacy authentication'; createdDateTime = '2026-03-02T09:20:00Z'; modifiedDateTime = '2026-11-12T02:00:00Z'; state = 'enabled'
        conditions = [ordered]@{ clientAppTypes = @('exchangeActiveSync', 'other'); applications = [ordered]@{ includeApplications = @('All') }; users = [ordered]@{ includeUsers = @('All'); excludeGroups = @((Id 'd001')) } }
        grantControls = [ordered]@{ operator = 'OR'; builtInControls = @('block') }
    }
    $device = [ordered]@{
        id = (Id 'c003'); displayName = 'Require compliant device for Office 365'; createdDateTime = '2026-05-20T04:00:00Z'; modifiedDateTime = '2026-10-01T02:00:00Z'; state = 'enabledForReportingButNotEnforced'
        conditions = [ordered]@{ clientAppTypes = @('browser', 'mobileAppsAndDesktopClients'); applications = [ordered]@{ includeApplications = @('Office365') }; users = [ordered]@{ includeUsers = @('All'); excludeGroups = @((Id 'd001')) } }
        grantControls = [ordered]@{ operator = 'OR'; builtInControls = @('compliantDevice') }
    }
    $objects = [ordered]@{
        'entra/organization' = @([ordered]@{ id = $tenant; displayName = 'Contoso'; countryLetterCode = 'AU'; verifiedDomains = @([ordered]@{ name = 'contoso.example'; isDefault = $true }) })
        'entra/conditional-access-policy' = @($mfa, $legacy, $device)
        'entra/named-location-policy' = @(
            [ordered]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = (Id 'b001'); displayName = 'Melbourne office'; isTrusted = $true; ipRanges = @([ordered]@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '203.0.113.0/24' }) }
        )
        'entra/group' = @(
            [ordered]@{ id = (Id 'd001'); displayName = 'CA break-glass exclusions'; description = 'Emergency access accounts left out of Conditional Access'; mailNickname = 'cabreakglass'; mailEnabled = $false; securityEnabled = $true; groupTypes = @()
                members = @((Id 'a001'); if ($Day -lt 3) { Id 'a002' }); owners = @((Id 'a003')) }
            [ordered]@{ id = (Id 'd002'); displayName = 'Finance'; description = 'Finance team'; mailNickname = 'finance'; mailEnabled = $false; securityEnabled = $true; groupTypes = @(); members = @((Id 'a004')); owners = @((Id 'a003')) }
        )
        'entra/identity-governance-lifecycle-workflow' = @(
            [ordered]@{ id = (Id 'e001'); displayName = 'Leaver offboarding'; category = 'leaver'; isEnabled = $true; isSchedulingEnabled = $true
                executionConditions = [ordered]@{ '@odata.type' = '#microsoft.graph.identityGovernance.triggerAndScopeBasedConditions'; trigger = [ordered]@{ timeBasedAttribute = 'employeeLeaveDateTime'; offsetInDays = 0 } }
                tasks = @(
                    [ordered]@{ displayName = 'Disable user account'; taskDefinitionId = '1dfdfcc7-52fa-4c2e-bf3a-e3919cc12950'; isEnabled = $true }
                    [ordered]@{ displayName = 'Remove user from all groups'; taskDefinitionId = 'b3a31406-2a15-4c9a-b25b-a658fa5f07fc'; isEnabled = ($Day -lt 3) }
                    [ordered]@{ displayName = 'Remove all licenses for user'; taskDefinitionId = '8fa97d28-3e52-4985-b3a9-a1126f9b8b4e'; isEnabled = $true }
                ) }
        )
    }
    if ($Day -lt 3) {
        $objects['entra/named-location-policy'] += [ordered]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = (Id 'b002'); displayName = 'Sydney branch'; isTrusted = $true; ipRanges = @([ordered]@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '198.51.100.0/24' }) }
    }
    $objects
}

$snapshots = @()
foreach ($day in 1..3) {
    $id = "202612{0:d2}T020000Z_$tenant" -f (28 + $day)
    $snapshots += $id
    $types = foreach ($pair in (Get-DemoObjects -Day $day).GetEnumerator()) {
        $entry = $catalogue[$pair.Key]
        $refs = foreach ($o in $pair.Value) {
            $store.WriteObject($pair.Key, [string]$entry.source.apiVersion, [string]$entry.source.path, [string]$o.id, [string]$o.displayName,
                ($o | ConvertTo-Json -Depth 20 -Compress), [string[]]@($entry.volatile))
        }
        [ordered]@{ type = $pair.Key; status = 'complete'; count = @($refs).Count
            objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } }) }
    }
    $null = $store.WriteManifest(([ordered]@{ formatVersion = '1.0.0'; snapshotId = $id; tenantId = $tenant
                startedAt = "2026-12-$(28 + $day)T02:00:00Z"; completedAt = "2026-12-$(28 + $day)T02:03:00Z"; maesterVersion = '3.2.0'; status = 'complete'
                types = @($types); gaps = @() } | ConvertTo-Json -Depth 20))
}

# The tenant now, for the emulator: day 3, plus the users the groups and policies name.
$scenario = Join-Path -Path $work -ChildPath 'tenant/now'
$null = New-Item -ItemType Directory -Force -Path $scenario
$live = foreach ($pair in (Get-DemoObjects -Day 3).GetEnumerator()) { foreach ($o in $pair.Value) { [ordered]@{ type = $pair.Key; key = $o.id; object = $o } } }
$users = @(@('a001', 'Break Glass One'), @('a002', 'Break Glass Two'), @('a003', 'Identity Admin'), @('a004', 'Pat Finance'), @('a009', 'New Contractor'))
$live = @($live) + @($users | ForEach-Object { [ordered]@{ type = 'entra/user'; key = (Id $_[0]); object = [ordered]@{ id = (Id $_[0]); displayName = $_[1]; userPrincipalName = ($_[1] -replace ' ', '.').ToLower() + '@contoso.example' } } })
[ordered]@{ objects = @($live) } | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $scenario 'live.json') -Encoding utf8
[ordered]@{ name = 'now'; description = 'The Contoso demo tenant as it is now.'; context = [ordered]@{ tenantId = $tenant; account = 'admin@contoso.example'; authType = 'Delegated'; environment = 'Global' } } |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $scenario 'scenario.json') -Encoding utf8
$null = Enable-MtGraphFixture -Mode Emulate -Path (Split-Path -Path $scenario -Parent) -Scenario 'now'

try {
    $model = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($store, $tenant)
    $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($model)
    $browser.RestoreHost = & (Get-Module Maester) { param($r) Get-MtBackupBrowserRestoreHost -Root $r } $root
    $browser.RestoreHost.Account = 'admin@contoso.example'
    # Show a store path like a person's, not the temporary folder the demo writes to.
    $browser.RestoreHost.StorePath = '~/MaesterBackup'
    $browser.RestoreHost.SavePrompt = [System.Func[string, string]] { param($text) '~/MaesterBackup/restores/prompts/20261231T093000Z-5f2c1a.md' }

    $styles = [System.Enum]::GetNames([Maester.Engine.Backup.Browser.MtStyle])
    $scenes = [System.Collections.Generic.List[object]]::new()
    $script:scene = $null

    function Start-Scene([string] $Title) {
        $script:scene = [ordered]@{ title = $Title; frames = [System.Collections.Generic.List[object]]::new() }
        $scenes.Add($script:scene)
    }
    # One frame: each row as runs of [style index, text].
    function Add-Frame([string] $Caption, [int] $Ms = 1800, [string] $Key) {
        $buffer = [Maester.Engine.Backup.Browser.MtScreenBuffer]::new($Width, $Height)
        $browser.Render($buffer)
        $rows = for ($y = 0; $y -lt $Height; $y++) {
            $runs = [System.Collections.Generic.List[object]]::new()
            $text = [System.Text.StringBuilder]::new(); $style = -1
            for ($x = 0; $x -lt $Width; $x++) {
                $s = [int]$buffer.StyleAt($x, $y)
                if ($s -ne $style -and $text.Length -gt 0) { $runs.Add(@($style, $text.ToString())); $null = $text.Clear() }
                $style = $s; $null = $text.Append($buffer.CharAt($x, $y))
            }
            if ($text.Length -gt 0) {
                $t = $text.ToString()
                if ($style -eq 0) { $t = $t.TrimEnd() }
                if ($t.Length -gt 0) { $runs.Add(@($style, $t)) }
            }
            , @($runs)
        }
        $frame = [ordered]@{ caption = $Caption; ms = $Ms; rows = @($rows) }
        if ($Key) { $frame.key = $Key }
        $script:scene.frames.Add($frame)
    }
    # A key press. Slow work (planning, restoring) runs after the frame that says so, as in the console, unless -Wait.
    function Send([System.ConsoleKey] $Key, [char] $Char = [char]0, [switch] $Later) {
        $null = $browser.Handle([Maester.Engine.Backup.Browser.MtInput]::FromKey($Key, $Char, 0))
        if (-not $Later) { while ($browser.HasPendingWork) { $browser.DoPendingWork() } }
    }
    function Finish-Work { while ($browser.HasPendingWork) { $browser.DoPendingWork() } }

    . (Join-Path -Path $PSScriptRoot -ChildPath "ConsoleDemoScript.ps1")
    if ($env:DEMO_DEBUG) { foreach ($s in $scenes) { foreach ($f in $s.frames) { "=== $($f.caption)"; foreach ($r in $f.rows) { -join ($r | ForEach-Object { $_[1] }) } } } }
}
finally {
    $null = Disable-MtGraphFixture
}

$out = [ordered]@{
    generatedBy = 'build/backup/Export-MtBackupConsoleDemo.ps1'
    width = $Width; height = $Height
    styles = $styles
    scenes = @($scenes)
}
$OutputPath = [System.IO.Path]::GetFullPath($OutputPath, (Get-Location).ProviderPath)
$null = New-Item -ItemType Directory -Force -Path (Split-Path -Path $OutputPath -Parent)
$out | ConvertTo-Json -Depth 20 -Compress | Set-Content -LiteralPath $OutputPath -Encoding utf8NoBOM
Remove-Item -LiteralPath $work -Recurse -Force
Write-Host "Wrote $OutputPath ($(@($scenes | ForEach-Object { $_.frames.Count } | Measure-Object -Sum).Sum) frames)."
