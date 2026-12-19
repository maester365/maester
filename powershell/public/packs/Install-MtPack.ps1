function Install-MtPack {
    <#
    .SYNOPSIS
    Installs a Maester Pack: tests, helpers and connectors that someone else publishes, checked and pinned before anything runs.

    .DESCRIPTION
    A pack comes from a GitHub repository (owner/repo, owner/repo/folder, owner/repo@ref or a github.com
    URL), a local folder, or, by its ID, from the packs that ship with Maester. A pack can also be named by its
    code, such as VBR: Maester finds the repository on packs.maester.cloud (see -Source). Before anything is saved:

    - the pack is fetched and read without running any of its code: its manifest, every file and what its
      scripts call;
    - a GitHub release must be at least the cooldown old (72 hours by default; PackPolicy.CooldownHours).
      Only an immutable release counts its publish date; otherwise the clock starts when this computer
      first sees the commit, so a moved tag starts the clock again. -IncludeRecent installs a newer one;
    - the pack policy and the signed blocklist are checked;
    - the PowerShell Gallery modules it declares are saved at their exact versions into the pack store,
      and the digest of each module folder is recorded;
    - you are shown a short summary of the pack (who publishes it, what it adds and reaches, and anything
      worth a second look) and asked to install it.

    A progress bar shows each step as it happens: finding the release, downloading, checking the files and
    saving modules.

    The approved files are copied into the read-only pack store under their digest, and the pack is
    written to maester-packs.lock.json (commit, digest, test IDs, risk and modules) and to the Packs list
    of maester-config.json. Commit both files: Restore-MtPack installs the same files on another computer
    or in a pipeline, and Invoke-Maester runs a pack only while its files still match the lock file.

    A pack that ships with Maester (by ID, such as maester.zero-trust-assessment) needs no approval. Installing it only
    saves and pins the modules it declares.

    For a pack from a public GitHub repository, Maester sends api.maester.dev one anonymous event: the
    pack's source and commit, and a random installation ID. It counts the install and lists the pack. Nothing
    is sent for a private repository or a local folder, or when MAESTER_DISABLE_TELEMETRY is set to 1.

    .PARAMETER Source
    Where the pack comes from: owner/repo, owner/repo/folder, owner/repo@ref, a github.com URL, a local
    folder, the ID of a pack that ships with Maester, or the pack's code, such as VBR or CNT.GWS.

    A code is looked up in this order: the packs that ship with Maester (ZTA), the packs already installed
    (which are installed again from where they came from), then the packs listed on packs.maester.cloud, which
    gives each code to one publisher. Maester downloads the site's whole list of packs, so the code is not sent,
    and installs the pack from the GitHub repository the list names, with the same checks as any other pack. The
    pack must have the code you typed. A folder of that name in the current folder wins over the code.
    A pack that is not listed on the site, such as a private pack, is installed by its repository.

    .PARAMETER Version
    The release to install, such as 1.2.0. By default the newest release that has met the cooldown.

    .PARAMETER Scope
    Project writes to the maester-config.json found from the current folder (created there if there is
    none); User writes to ~/.maester. By default the project when it has a config, else the user.

    .PARAMETER PackLock
    The lock file to write instead of the one Scope chooses.

    .PARAMETER AcceptRisk
    The highest risk a pack may have to be installed without asking: Low, Medium or High. Needed with
    -NonInteractive for a pack above Low.

    .PARAMETER IncludeRecent
    Install a release or commit that is newer than the cooldown.

    .PARAMETER NonInteractive
    Never ask. Used automatically when the input is redirected; then -AcceptRisk must cover the pack's risk.

    .PARAMETER Force
    Answer yes to the install question. A pack the scan finds High risk, or one newer than the cooldown,
    still needs its code typed unless -AcceptRisk and -IncludeRecent cover it.

    .PARAMETER Token
    A GitHub token that can read the pack's repository, as a SecureString, for a private or internal
    repository. It is used for this command only, is sent to api.github.com only, and is not stored. When it
    is given, no other sign-in is tried. Without it, Maester uses the first of these that can read the
    repository: the sign-in of Connect-MtGitHub in this session, the GitHub CLI (`gh auth token`, when gh is
    installed and signed in), then the GH_TOKEN and GITHUB_TOKEN environment variables. An environment
    variable can be read by every process and module in the session, including installed packs, so prefer
    the other ways outside a pipeline. A fine-grained token needs only read-only Contents access to the
    one repository.

    .PARAMETER PassThru
    Return the lock file entry of the pack. Without it, Install-MtPack writes one line saying what was
    installed and how to run it, and returns nothing.

    .EXAMPLE
    Install-MtPack VBR

    Installs the pack with the code VBR from the GitHub repository that packs.maester.cloud lists for it: the
    newest release that has met the cooldown, after showing what it can reach.

    .EXAMPLE
    Install-MtPack contoso/maester-google-workspace

    Installs a pack by its repository, for a pack that packs.maester.cloud does not list.

    .EXAMPLE
    Install-MtPack CNT -Version 1.2.0 -AcceptRisk Medium -NonInteractive

    Installs a given release in a pipeline.

    .EXAMPLE
    Install-MtPack maester.zero-trust-assessment

    Saves and pins the modules of the Zero Trust Assessment pack, which ships with Maester.

    .EXAMPLE
    Install-MtPack maester365/maester-pack-demo
    Invoke-Maester -Pack DEMO -SkipBuiltIn

    Installs the demo pack, then runs only its tests, by the pack's code.

    .EXAMPLE
    Install-MtPack contoso/private-pack -Token (Get-Secret -Name PackReadToken)

    Installs a pack from a private repository with a token read from a secret vault.

    .LINK
    https://maester.dev/docs/commands/Install-MtPack
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string] $Source,

        [Parameter()]
        [string] $Version,

        [Parameter()]
        [ValidateSet('Project', 'User')]
        [string] $Scope,

        [Parameter()]
        [string] $PackLock,

        [Parameter()]
        [ValidateSet('Low', 'Medium', 'High')]
        [string] $AcceptRisk = 'Low',

        [Parameter()]
        [switch] $IncludeRecent,

        [Parameter()]
        [switch] $NonInteractive,

        [Parameter()]
        [switch] $Force,

        [Parameter()]
        [switch] $PassThru,

        [Parameter()]
        [securestring] $Token
    )

    $where = Resolve-MtPackLockPath -PackLock $PackLock -Scope $Scope -Path (Get-Location).Path
    $lock = Read-MtPackLock -Path $where.LockPath
    $runConfig = Get-MtPackRunConfig -ConfigPath $where.ConfigPath
    $policy = Get-MtPackPolicy -RunConfig $runConfig
    $quiet = $NonInteractive -or (Test-MtPackNonInteractive)

    $before = @($lock.Packs | ForEach-Object { $_.Id })
    $script:__MtPackActivity = "Installing the Maester Pack $(ConvertTo-MtPackSafeText -Text $Source -MaxLength 80)"
    try {
        # A code (VBR) names the pack's source: a built-in pack, an installed pack, or one on packs.maester.cloud.
        $byCode = Resolve-MtPackCode -Source $Source -Lock $lock
        $expected = @{}
        if ($byCode) {
            Write-Verbose "The pack code $($byCode.Code) is $($byCode.Source) ($($byCode.From))."
            $Source = $byCode.Source
            if ($byCode.From -ne 'BuiltIn') { $expected.ExpectedCode = $byCode.Code }
        }
        # The installed pack the code chose, not another pack from the same repository.
        $previous = if ($byCode -and $byCode.Id) { $lock.Packs | Where-Object { $_.Id -eq $byCode.Id } | Select-Object -First 1 }
        else { $lock.Packs | Where-Object { $_.Id -eq $Source -or $_.Source -eq $Source } | Select-Object -First 1 }
        $entry = Invoke-MtPackInstall @expected -Token $Token -Source $Source -Version $Version -Lock $lock -Policy $policy -AcceptRisk $AcceptRisk -IncludeRecent:$IncludeRecent -Force:$Force -NonInteractive:$quiet -Previous $previous
    } finally {
        Write-MtPackProgress -Completed
    }
    if (-not $entry) { return }

    Write-MtPackLock -Path $where.LockPath -Lock $lock
    # One install event for each public pack this call added or replaced (Write-Telemetry says what is sent).
    foreach ($e in ($lock.Packs | Where-Object { $_.Id -eq $entry.Id -or $_.Id -notin $before })) {
        Write-Telemetry -EventName PackInstall -Pack $e
    }
    Wait-MtTelemetry
    if ($where.ConfigPath) {
        foreach ($e in ($lock.Packs | Where-Object { $_.Source -ne 'builtin' -and ($_.Id -eq $entry.Id -or $_.Id -notin $before) })) {
            Update-MtPackConfig -Path $where.ConfigPath -Id $e.Id -Entry ([ordered]@{ Id = $e.Id; Source = $e.Source; Version = $e.Version })
        }
    }
    Write-Verbose "The pack $($entry.Id) $($entry.Version) is in $($where.LockPath)."
    Show-MtPackInstalled -Entry $entry -LockPath $where.LockPath -ConfigPath $where.ConfigPath
    if ($PassThru) { $entry }
}
