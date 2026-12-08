function Show-MtPackApproval {
    <#
    .SYNOPSIS
    Shows the install prompt for a pack and returns whether it was approved (Maester Packs design, section 5.3).

    .DESCRIPTION
    Prints a short summary in the spirit of Install-Module: the pack, who publishes it and where it comes from,
    what it adds and reaches, and only then anything worth a second look (findings from the scan, a release
    younger than the cooldown, changes to the tenant). Everything that comes from the pack is cleaned
    (ConvertTo-MtPackSafeText) and Maester's own lines come last, so text in a pack cannot redraw them.

    The risk the scan gives (Low, Medium or High) is still recorded in the lock file and still decides what
    -AcceptRisk must cover without a console, but it is not shown as a label: the reasons are shown instead.

    - Most packs: Yes or No, default No. -Force answers Yes.
    - A pack with a High finding, or content younger than the release cooldown: the pack code is typed to
      confirm; without a console, -AcceptRisk High or -IncludeRecent is required. -Force answers these only
      when -AcceptRisk and -IncludeRecent cover them.

    Returns Approved, Cancelled (the person said no, which is not an error) and Reason (why not).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The install prompt is written for a person at the console.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [pscustomobject] $Candidate,
        [Parameter()] [ValidateSet('Low', 'Medium', 'High')] [string] $AcceptRisk = 'Low',
        [Parameter()] [switch] $IncludeRecent,
        [Parameter()] [switch] $Force,
        [Parameter()] [switch] $NonInteractive,
        # The pack replaces this version (Update-MtPack): what changed is shown.
        [Parameter()] [AllowNull()] [object] $Previous
    )

    $m = $Candidate.Manifest
    $safe = { param($t, $max = 120) ConvertTo-MtPackSafeText -Text $t -MaxLength $max }
    $riskOrder = @('Low', 'Medium', 'High')
    $console = Get-MtConsoleMode
    $style = { param($text, $s) Format-MtConsoleText $text -Style $s -Console $console }
    $dot = if ($console.Unicode) { ' · ' } else { ' - ' }
    $arrow = if ($console.Unicode) { '→' } else { '->' }
    $bullet = if ($console.Unicode) { '•' } else { '-' }
    $code = & $safe $m.Code 30
    $publisher = & $safe $(if ($Candidate.Kind -eq 'GitHub') { $Candidate.Owner } else { $m.Publisher }) 60
    $result = { param([bool] $approved, [bool] $cancelled, [string] $reason) [pscustomobject]@{ Approved = $approved; Cancelled = $cancelled; Reason = $reason } }
    $lines = [System.Collections.Generic.List[string]]::new()

    # The pack: code, name and version, then who publishes it and where it comes from.
    $version = if ($Previous) { "v$(& $safe $Previous.Version 30) $arrow v$(& $safe $m.Version 30)" } else { "v$(& $safe $m.Version 30)" }
    $lines.Add('')
    $lines.Add("  $(& $style $code 'Accent')  $(& $style (& $safe $m.Name 80) 'Bold')  $(& $style $version 'Dim')")
    $from = switch ($Candidate.Kind) {
        'GitHub' {
            $at = if ($Candidate.Ref -and $Candidate.Ref -ne $Candidate.Commit) { & $safe $Candidate.Ref 40 } else { $Candidate.Commit.Substring(0, 7) }
            "github.com/$($Candidate.Owner)/$($Candidate.Repo)$(if ($Candidate.Folder) { "/$($Candidate.Folder)" }) ($at)"
        }
        'Local' { "$(& $safe $Candidate.Path 160)" }
        default { 'ships with Maester' }
    }
    $lines.Add('  ' + (& $style (@($(if ($publisher) { "by $publisher" }), $from) -join $dot) 'Dim'))
    if ($m.PSObject.Properties['Description'] -and $m.Description) { $lines.Add('  ' + (& $style (& $safe $m.Description 200) 'Dim')) }
    $lines.Add('')

    # What it adds and what it reaches, in a sentence or two.
    $connectors = @($m.Connectors | ForEach-Object { "the $(& $safe $(if ($_.PSObject.Properties['DisplayName'] -and $_.DisplayName) { $_.DisplayName } else { $_.Service }) 60) connector" })
    $adds = @()
    if ($Candidate.TestIds.Count -gt 0) { $adds += "$($Candidate.TestIds.Count) $(if ($Candidate.TestIds.Count -eq 1) { 'test' } else { 'tests' })" }
    $adds += $connectors
    $changes = ''
    if ($Previous) {
        $added = @($Candidate.TestIds | Where-Object { $_ -notin @($Previous.Tests) })
        $removed = @(@($Previous.Tests) | Where-Object { $_ -notin $Candidate.TestIds })
        if ($added.Count -or $removed.Count) { $changes = " ($($added.Count) new, $($removed.Count) removed)" }
    }
    $lines.Add("  Adds $(if ($adds) { $adds -join ' and ' } else { 'nothing' })$changes.")
    $scopes = @($m.Uses.GraphScopes | ForEach-Object { & $safe $_ 80 })
    $reach = @(@($m.Uses.Services) + @($m.Connectors | ForEach-Object { $_.Service }) | Where-Object { $_ -and $_ -ne 'Graph' } | Select-Object -Unique | ForEach-Object { & $safe $_ 60 })
    $hosts = @($m.Uses.Network | ForEach-Object { & $safe $_ 80 })
    $reaches = @()
    if ($scopes) { $reaches += "Microsoft Graph ($($scopes -join ', '))" }
    $reaches += $reach
    if ($hosts) { $reaches += $hosts }
    if ($reaches) { $lines.Add("  Reaches $($reaches -join ', ').") }
    if ($Candidate.Modules.Count -gt 0) {
        $lines.Add("  Uses $(@($Candidate.Modules | ForEach-Object { "$($_.Name) $($_.Version)$(if ($_.Source -eq 'External') { ' (your installed copy)' })" }) -join ', ').")
    }
    foreach ($b in $Candidate.Binaries) {
        $lines.Add("  Includes $(& $safe $b.Path 80) ($($b.Kind), $([math]::Ceiling($b.Size / 1KB)) KB$(if ($b.Signer) { ", signed by $(& $safe $b.Signer 60)" }), sha256 $($b.Sha256.Substring(0, 16))...).")
    }

    # Only what deserves a second look: tenant changes, an archived repository, a young release, scan findings.
    # The modules it uses are already listed above, so that finding is not repeated.
    $notes = [System.Collections.Generic.List[object]]::new()
    if (@($m.Uses.TenantWrites).Count -gt 0) { $notes.Add(@("It can change your tenant: $(@($m.Uses.TenantWrites | ForEach-Object { & $safe $_ 80 }) -join ', ').", 'Failed')) }
    if ($Candidate.Kind -eq 'GitHub' -and $Candidate.Archived) { $notes.Add(@('The repository is archived, so the pack is no longer maintained.', 'Error')) }
    $cooldownMet = $true
    if ($Candidate.Kind -eq 'GitHub') {
        $cooldownMet = [bool]$Candidate.CooldownMet
        if (-not $cooldownMet) {
            $notes.Add(@("This version is $($Candidate.AgeHours) hours old. New versions usually wait $($Candidate.CooldownHours) hours, so a bad release can be caught before anyone installs it.", 'Error'))
        }
        if ($Candidate.Newer) { $notes.Add(@("A newer version, $(& $safe $Candidate.Newer.TagName 40), is only $($Candidate.Newer.AgeHours) hours old. Add -Version $(& $safe $Candidate.Newer.TagName 40) -IncludeRecent to install it instead.", $null)) }
    }
    $findings = @($Candidate.Findings | Where-Object { $_.Code -ne 'Dependencies' } | Sort-Object { $riskOrder.IndexOf($_.Severity) } -Descending)
    foreach ($f in ($findings | Select-Object -First 5)) {
        $where = if ($f.File) { " ($(& $safe $f.File 80)$(if ($f.Line) { ":$($f.Line)" }))" } else { '' }
        $notes.Add(@("$(& $safe $f.Message 160)$where", $(if ($f.Severity -eq 'High') { 'Error' })))
    }
    if ($findings.Count -gt 5) { $notes.Add(@("And $($findings.Count - 5) more. Test-MtPack shows them all.", 'Dim')) }
    if ($notes.Count -gt 0) {
        $lines.Add('')
        $lines.Add('  Worth knowing:')
        foreach ($n in $notes) { $lines.Add("    $bullet $(if ($n[1]) { & $style $n[0] $n[1] } else { $n[0] })") }
    }

    $lines.Add('')
    $lines.Add((& $style '  A pack runs PowerShell code in your Maester session. Only install packs from publishers you trust.' 'Dim'))
    $lines.Add('')
    foreach ($line in $lines) { Write-Host $line }

    $verb = if ($Previous) { 'update' } else { 'install' }
    $done = if ($Previous) { 'updated' } else { 'installed' }
    $needsTypedConfirmation = $Candidate.Risk -eq 'High' -or -not $cooldownMet
    $accepted = $riskOrder.IndexOf($AcceptRisk) -ge $riskOrder.IndexOf($Candidate.Risk)
    if ($NonInteractive) {
        if (-not $accepted) { return (& $result $false $false "The pack $code is $($Candidate.Risk) risk. Without a console, add -AcceptRisk $($Candidate.Risk) to $verb it.") }
        if (-not $cooldownMet -and -not $IncludeRecent) { return (& $result $false $false "The pack $code is newer than the $($Candidate.CooldownHours)-hour release cooldown. Add -IncludeRecent to $verb it anyway.") }
        return (& $result $true $false $null)
    }
    if ($needsTypedConfirmation -and -not ($accepted -and ($cooldownMet -or $IncludeRecent) -and $Force)) {
        # The code is what the person sees above and in every test ID of the pack.
        $answer = Read-MtPackConfirmation -Prompt "  To $verb it, type $(& $style $code 'Accent') (or press Enter to cancel)"
        if (-not $answer) { return (& $result $false $true "Cancelled. The pack $code was not $done.") }
        if ($answer -ne $code) { return (& $result $false $false "The pack $code was not ${done}: confirming takes its code, $code, not '$(& $safe $answer 40)'.") }
        return (& $result $true $false $null)
    }
    if ($Force) { return (& $result $true $false $null) }
    $question = if ($Previous) { "Update ${code} to v$(& $safe $m.Version 30)?" } elseif ($publisher) { "Install ${code} from ${publisher}?" } else { "Install ${code}?" }
    $answer = Read-MtPackConfirmation -Prompt "  $question [Y] Yes  [N] No (default is `"N`")"
    if ($answer -match '^(y|yes)$') { return (& $result $true $false $null) }
    & $result $false $true "Cancelled. The pack $code was not $done."
}

function Read-MtPackConfirmation {
    <#
    .SYNOPSIS
    Reads the answer to a pack prompt from the console.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Prompt)
    (Read-Host -Prompt $Prompt).Trim()
}
