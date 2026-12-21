function Test-MtPackContent {
    <#
    .SYNOPSIS
    Validates a pack folder and scans it locally, without running any of it (Maester Packs design, sections 4.3 and 9.6).

    .DESCRIPTION
    Reads the manifest, every file and the AST of every PowerShell file, and returns:

    - Errors: what stops the pack from being installed or loaded. The manifest rules; no symbolic links,
      no paths that differ only in case, at most 50 MB per pack and 20 MB per file; PowerShell files that
      hold only function definitions; function names unique within the pack (DuplicateFunctionName); test
      IDs 'MP.<Code>.<number>' (or 'MP.<Code>' for a family; '<Code>.<number>' for a pack that ships with Maester) and suite IDs that start with the code; no
      reserved tags; services that are built in, declared by the pack's connectors or listed in
      Uses.Services; and reach that the code shows but Uses does not declare (a literal web host, a module
      it imports, a tenant write).
    - Findings: what a person should read before installing (Severity Medium or High, Code, Message, File, Line).
    - Risk: Low (text only and nothing to read), Medium (findings, or Gallery modules), or High (compiled or
      encoded content, archives, tenant writes, write scopes, or modules from outside the store).
    - Binaries: every file whose bytes are not text, with its size and SHA-256. The manifest's Banner and the
      Guide's screenshots are not, when they really are PNG, JPEG or WebP images of at most 1 MB.
    - Tests: the pack's tests as the engine reads them, and TestIds.
    - Digest and Files: as Get-MtPackDigest returns them.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The pack folder (holding maester-pack.json).
        [Parameter(Mandatory)]
        [string] $Path,

        # The pack is published by maester365.
        [Parameter()]
        [switch] $Official,

        # Services that packs this one requires provide (their connectors' service names).
        [Parameter()]
        [string[]] $RequiredService = @()
    )

    $root = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    $read = Read-MtPackManifest -Path $root -Official:$Official
    $errors = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($e in $read.Errors) { $errors.Add($e) }
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($w in $read.Warnings) { $warnings.Add($w) }
    $findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $binaries = [System.Collections.Generic.List[pscustomobject]]::new()
    $fail = { param($code, $message) $errors.Add([pscustomobject]@{ Code = $code; Message = $message }) }
    $find = { param($severity, $code, $message, $file, $line) $findings.Add([pscustomobject]@{ Severity = $severity; Code = $code; Message = $message; File = $file; Line = $line }) }
    $manifest = $read.Manifest
    # A pack that ships with Maester (in its packs folder) uses test IDs without the MP prefix.
    $builtIn = [bool](@(Get-MtBuiltInPack) | Where-Object { [System.IO.Path]::GetFullPath($_.Root).TrimEnd('/', '\') -eq $root.TrimEnd('/', '\') })

    # Files: links, case, size, and what is not text.
    $all = @(Get-ChildItem -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '[\\/]\.git([\\/]|$)' })
    foreach ($link in ($all | Where-Object { $_.LinkType -or ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })) {
        & $fail 'SymbolicLink' "The pack contains a symbolic link: $([System.IO.Path]::GetRelativePath($root, $link.FullName))."
    }
    $digest = Get-MtPackDigest -Path $root
    foreach ($group in ($digest.Files | Group-Object { $_.Path.ToLowerInvariant() } | Where-Object Count -GT 1)) {
        & $fail 'CaseCollision' "These paths differ only in case: $($group.Group.Path -join ', ')."
    }
    $total = ($digest.Files | Measure-Object -Property Size -Sum).Sum
    if ($total -gt 50MB) { & $fail 'TooLarge' "The pack is $([math]::Round($total / 1MB, 1)) MB; at most 50 MB is allowed." }
    $archive = @('.zip', '.nupkg', '.7z', '.tar', '.gz', '.tgz', '.rar', '.cab', '.msi', '.jar', '.whl')
    $compiled = @('.dll', '.exe', '.so', '.dylib', '.pyc', '.pyo', '.wasm', '.class', '.node')
    # The manifest's Banner and the Guide's screenshots are images no code can load, so they are not scanned as
    # binary content once their bytes show they really are the PNG, JPEG or WebP their names say, at most 1 MB.
    $banner = if ($manifest -and $manifest.PSObject.Properties['Banner'] -and $manifest.Banner) { ([string]$manifest.Banner).Replace('\', '/') -replace '^\./', '' }
    $images = @(@($banner) + @(Get-MtPackGuideScreenshot -Root $root -Manifest $manifest) | Where-Object { $_ })
    foreach ($f in $digest.Files) {
        if ($f.Size -gt 20MB) { & $fail 'TooLarge' "$($f.Path) is $([math]::Round($f.Size / 1MB, 1)) MB; at most 20 MB is allowed per file." }
        $full = Join-Path $root $f.Path
        $extension = [System.IO.Path]::GetExtension($f.Path).ToLowerInvariant()
        if ($f.Path -cin $images -and $f.Size -le 1MB -and (Test-MtPackImageFile -Path $full)) { continue }
        if ($extension -in $archive -or $extension -in $compiled -or (Test-MtPackBinaryFile -Path $full)) {
            $kind = if ($extension -in $archive) { 'archive' } elseif ($extension -in $compiled) { 'compiled code' } else { 'binary content' }
            $signer = $null
            if ($IsWindows -and $extension -in '.dll', '.exe') {
                try { $signature = Get-AuthenticodeSignature -LiteralPath $full -ErrorAction Stop; if ($signature.SignerCertificate) { $signer = $signature.SignerCertificate.GetNameInfo('SimpleName', $false) } } catch { Write-Debug $_ }
            }
            $binaries.Add([pscustomobject]@{ Path = $f.Path; Size = $f.Size; Sha256 = $f.Sha256; Kind = $kind; Signer = $signer })
            & $find 'High' 'Unscannable' "$($f.Path) is $kind that could not be scanned." $f.Path $null
            continue
        }
        if ($extension -in '.ps1', '.psm1', '.psd1', '.json', '.md', '.txt', '.yml', '.yaml', '.xml') {
            $text = [System.IO.File]::ReadAllText($full)
            if ([regex]::IsMatch($text, '[A-Za-z0-9+/]{4096,}={0,2}')) { & $find 'High' 'EncodedContent' "$($f.Path) holds a long encoded block that could not be scanned." $f.Path $null }
        }
    }

    if (-not $manifest) {
        return [pscustomobject]@{ Manifest = $null; Errors = $errors.ToArray(); Warnings = $warnings.ToArray(); Findings = $findings.ToArray(); Risk = 'High'; Binaries = $binaries.ToArray(); Tests = @(); TestIds = @(); Digest = $digest.Digest; Files = $digest.Files }
    }

    # The folders and files the manifest names.
    foreach ($folder in @($manifest.Suites) + @($manifest.Helpers)) {
        if (-not (Test-Path -LiteralPath (Join-Path $root $folder) -PathType Container)) { & $fail 'InvalidManifest' "The folder '$folder' named in maester-pack.json does not exist." }
    }
    foreach ($c in $manifest.Connectors) {
        if ($c.File -and -not (Test-Path -LiteralPath (Join-Path $root $c.File) -PathType Leaf)) { & $fail 'InvalidManifest' "The connector file '$($c.File)' does not exist." }
    }

    # Every PowerShell file: function definitions only; names unique; then the scan.
    $functionFiles = @{}
    $declaredHosts = @($manifest.Uses.Network)
    $declaredModules = @(@($manifest.Uses.Modules) + @($manifest.Uses.UserModules) | ForEach-Object { [string]$_.Name })
    $declaredWrites = @($manifest.Uses.TenantWrites).Count -gt 0
    $scriptFiles = @($digest.Files | Where-Object { $_.Path -match '\.ps(m?)1$' })
    $scanned = 0
    $writeCandidates = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($f in $scriptFiles) {
        # A pack with a thousand tests takes a while to read, so the count moves while it does.
        if ($scanned++ % 50 -eq 0 -and $scriptFiles.Count -gt 50) { Write-MtPackProgress "Checking the pack's files ($scanned of $($scriptFiles.Count))" }
        $scan = Test-MtPackScriptFile -Path (Join-Path $root $f.Path) -DeclaredHost $declaredHosts -DeclaredModule $declaredModules -DeclaredWrites:$declaredWrites
        foreach ($e in $scan.Errors) { & $fail $e.Code "$($f.Path), line $($e.Line): $($e.Message)" }
        foreach ($finding in $scan.Findings) { & $find $finding.Severity $finding.Code $finding.Message $f.Path $finding.Line }
        foreach ($w in @($scan.WriteCommands)) { $writeCandidates.Add([pscustomobject]@{ Name = $w.Name; Line = $w.Line; File = $f.Path }) }
        foreach ($name in $scan.Functions) {
            $key = $name.ToLowerInvariant()
            if ($functionFiles.ContainsKey($key)) { & $fail 'DuplicateFunctionName' "The function $name is defined in both $($functionFiles[$key]) and $($f.Path). Function names must be unique within a pack." }
            else { $functionFiles[$key] = $f.Path }
        }
    }
    # A command with a verb that changes something, which the pack does not define and PowerShell, Pester and Maester
    # do not provide, is most likely an Exchange Online or Security & Compliance command: a possible change to the tenant.
    $knownModules = 'Microsoft.PowerShell.Core', 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Security', 'Microsoft.PowerShell.Archive', 'ThreadJob', 'Pester', 'Maester'
    foreach ($group in ($writeCandidates | Group-Object { $_.Name.ToLowerInvariant() })) {
        $first = $group.Group[0]
        if ($functionFiles.ContainsKey($group.Name)) { continue }
        if (Get-Command -Name $first.Name -Module $knownModules -ErrorAction Ignore) { continue }
        & $find 'Medium' 'PossibleTenantWrite' "Runs $($first.Name), a command that can change something (an Exchange Online or other service command?), and Uses.TenantWrites declares no change to your tenant." $first.File $first.Line
    }
    foreach ($c in $manifest.Connectors) {
        foreach ($fn in 'Connect', 'Test', 'Disconnect', 'Describe', 'Renew') {
            if ($c.PSObject.Properties[$fn] -and $c.$fn -and -not $functionFiles.ContainsKey(([string]$c.$fn).ToLowerInvariant())) {
                & $fail 'InvalidManifest' "The connector '$($c.Service)' names the function $($c.$fn), which the pack does not define."
            }
        }
    }
    foreach ($name in $manifest.Exports) {
        if (-not $functionFiles.ContainsKey($name.ToLowerInvariant())) { & $fail 'InvalidManifest' "Exports names the function $name, which the pack does not define." }
    }

    # Tests: the 3.0 rules, plus the pack rules.
    if ($scriptFiles.Count -gt 50) { Write-MtPackProgress "Reading the pack's tests" }
    $tests = @()
    $packServices = @($manifest.Connectors | ForEach-Object { [string]$_.Service }) + @($RequiredService) + @($manifest.Uses.Services)
    $reservedTags = Get-MtPackReservedTag
    foreach ($folder in $manifest.Suites) {
        $suiteRoot = Join-Path $root $folder
        if (-not (Test-Path -LiteralPath $suiteRoot -PathType Container)) { continue }
        $suiteTests = @(Get-MtNativeTestInventory -Path $suiteRoot -Root $suiteRoot -WarningAction SilentlyContinue)
        foreach ($suiteFile in (Get-ChildItem -LiteralPath $suiteRoot -Recurse -File -Filter 'suite.json' -ErrorAction SilentlyContinue)) {
            try { $suite = Get-Content -LiteralPath $suiteFile.FullName -Raw | ConvertFrom-Json -ErrorAction Stop } catch { & $fail 'InvalidManifest' "$([System.IO.Path]::GetRelativePath($root, $suiteFile.FullName)) is not valid JSON."; continue }
            $relative = [System.IO.Path]::GetRelativePath($root, $suiteFile.FullName)
            if ($manifest.Code -and -not ($suite.PSObject.Properties['Id'] -and ([string]$suite.Id -eq $manifest.Code -or ([string]$suite.Id).StartsWith("$($manifest.Code).", [System.StringComparison]::OrdinalIgnoreCase)))) {
                & $fail 'InvalidSuite' "$relative has the Id '$($suite.Id)'; a suite in a pack must have the pack's code as its Id or start with it, such as '$($manifest.Code)' or '$($manifest.Code).Admin'."
            }
            foreach ($tag in @($(if ($suite.PSObject.Properties['Tags']) { $suite.Tags }))) {
                if ($reservedTags -contains [string]$tag) { & $fail 'ReservedTag' "$relative sets the tag '$tag', which is reserved for the checks that ship with Maester." }
            }
        }
        foreach ($t in $suiteTests) {
            $file = [System.IO.Path]::GetRelativePath($root, $t.File)
            foreach ($e in $t.Errors) { & $fail $e.Code "$file, line $($e.Line): $($e.Message)" }
            if ($t.Id -and $manifest.Code -and -not (Test-MtPackTestId -Id $t.Id -Code $manifest.Code -BuiltIn:$builtIn)) {
                $prefix = Get-MtPackTestIdPrefix -Code $manifest.Code -BuiltIn:$builtIn
                & $fail 'InvalidTestId' "$file has the ID $($t.Id); every test in this pack must have an ID that starts with $prefix., such as $prefix.0001."
            }
            foreach ($tag in @($t.Tag)) {
                if ($reservedTags -contains [string]$tag) { & $fail 'ReservedTag' "$file sets the tag '$tag', which is reserved for the checks that ship with Maester." }
            }
            foreach ($s in @($t.UnregisteredServices)) {
                if (-not ($packServices | Where-Object { $_ -eq $s })) { & $fail 'UnknownService' "$file lists the service '$s', which is neither built in nor provided by a connector of this pack or a pack it requires." }
            }
        }
        $tests += $suiteTests
    }
    foreach ($group in ($tests | Where-Object Id | Group-Object { $_.Id.ToLowerInvariant() } | Where-Object Count -GT 1)) {
        & $fail 'DuplicateId' "The ID $($group.Group[0].Id) is used by more than one test: $(($group.Group | ForEach-Object { [System.IO.Path]::GetRelativePath($root, $_.File) }) -join ', ')."
    }

    # What the manifest says the pack reaches.
    if (@($manifest.Uses.Modules).Count -gt 0) {
        & $find 'Medium' 'Dependencies' "The pack uses $(@($manifest.Uses.Modules).Count) PowerShell Gallery module(s): $(($manifest.Uses.Modules | ForEach-Object { "$($_.Name) $($_.Version)" }) -join ', ')." $null $null
    }
    if (@($manifest.Uses.UserModules).Count -gt 0) {
        $named = ($manifest.Uses.UserModules | ForEach-Object { $v = if ($_.PSObject.Properties['Version'] -and $_.Version) { " $($_.Version)" } elseif ($_.PSObject.Properties['MinimumVersion'] -and $_.MinimumVersion) { " $($_.MinimumVersion) or newer" } else { '' }; "$($_.Name)$v" }) -join ', '
        # Externally managed code: the lock cannot pin it, so the risk and the policy say so (Sam Erde's review of the design).
        & $find 'High' 'UserModules' "The pack runs your own install of $named in a separate PowerShell process. Maester does not save, pin or check those files, so a change to them needs no new approval." $null $null
    }
    $writeScopes = @($manifest.Uses.GraphScopes | Where-Object { $_ -match 'ReadWrite|\.Write(\.|$)|\.Manage[A-Za-z]*(\.|$)|FullControl|\.Send(\.|$)' })
    if ($writeScopes) { & $find 'High' 'WriteScope' "The pack asks for Microsoft Graph scopes that can change your tenant: $($writeScopes -join ', ')." $null $null }
    if ($declaredWrites) { & $find 'High' 'TenantWrite' "The pack declares changes it can make to your tenant: $(@($manifest.Uses.TenantWrites) -join ', ')." $null $null }

    $risk = if ($findings | Where-Object Severity -EQ 'High') { 'High' } elseif ($findings.Count -gt 0) { 'Medium' } else { 'Low' }
    [pscustomobject]@{
        Manifest = $manifest
        Errors   = $errors.ToArray()
        Warnings = $warnings.ToArray()
        Findings = $findings.ToArray()
        Risk     = $risk
        Binaries = $binaries.ToArray()
        Tests    = $tests
        TestIds  = [string[]]@($tests | Where-Object Id | ForEach-Object { $_.Id } | Sort-Object -Unique)
        Digest   = $digest.Digest
        Files    = $digest.Files
    }
}

function Test-MtPackBinaryFile {
    <#
    .SYNOPSIS
    True when a file's first 8000 bytes hold a NUL byte, which text files do not (the way Git tells binaries apart).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [string] $Path)

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $buffer = [byte[]]::new(8000)
        $read = $stream.Read($buffer, 0, $buffer.Length)
        # UTF-16 text has NUL bytes too; its byte order mark says so.
        if ($read -ge 2 -and (($buffer[0] -eq 0xFF -and $buffer[1] -eq 0xFE) -or ($buffer[0] -eq 0xFE -and $buffer[1] -eq 0xFF))) { return $false }
        for ($i = 0; $i -lt $read; $i++) { if ($buffer[$i] -eq 0) { return $true } }
        $false
    } finally { $stream.Dispose() }
}

function Test-MtPackImageFile {
    <#
    .SYNOPSIS
    True when a file's first bytes are those of the PNG, JPEG or WebP image its extension names.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [string] $Path)

    $head = [byte[]]::new(12)
    $stream = [System.IO.File]::OpenRead($Path)
    try { $read = $stream.Read($head, 0, $head.Length) } finally { $stream.Dispose() }
    if ($read -lt 12) { return $false }
    switch -Regex ([System.IO.Path]::GetExtension($Path).ToLowerInvariant()) {
        '^\.png$' { return $head[0] -eq 0x89 -and $head[1] -eq 0x50 -and $head[2] -eq 0x4E -and $head[3] -eq 0x47 }
        '^\.jpe?g$' { return $head[0] -eq 0xFF -and $head[1] -eq 0xD8 -and $head[2] -eq 0xFF }
        '^\.webp$' { return [System.Text.Encoding]::ASCII.GetString($head, 0, 4) -eq 'RIFF' -and [System.Text.Encoding]::ASCII.GetString($head, 8, 4) -eq 'WEBP' }
    }
    $false
}

function Get-MtPackGuideScreenshot {
    <#
    .SYNOPSIS
    The pack-relative paths of the screenshots the manifest's Guide file lists, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Root,
        [Parameter()] $Manifest
    )

    if (-not $Manifest -or -not $Manifest.PSObject.Properties['Guide'] -or $Manifest.Guide -isnot [string]) { return }
    if (-not (Test-MtPackRelativePath -Path $Manifest.Guide)) { return }
    $file = Join-Path $Root $Manifest.Guide
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return }
    $guide = try { Get-Content -LiteralPath $file -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { $null }
    if ($guide -isnot [pscustomobject] -or -not $guide.PSObject.Properties['Screenshots']) { return }
    foreach ($shot in @($guide.Screenshots | Select-Object -First 6)) {
        if ($shot -is [pscustomobject] -and $shot.Path -is [string] -and (Test-MtPackRelativePath -Path $shot.Path)) { $shot.Path.Replace('\', '/') -replace '^\./', '' }
    }
}

function Get-MtPackReservedTag {
    <#
    .SYNOPSIS
    Returns the tags a pack cannot set: the built-in suite and source names (Maester Packs design, section 4.4).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    [string[]]@('Maester', 'MT', 'CIS', 'CISA', 'EIDSCA', 'ORCA', 'AD', 'ASD', 'DISA', 'SecureScore', 'AZDO', 'XSPM', 'All', 'Custom')
}

function Test-MtPackScriptFile {
    <#
    .SYNOPSIS
    Checks one PowerShell file of a pack: function definitions only, then scans it for what it reaches.

    .DESCRIPTION
    Returns Functions (the names defined at the top level), Errors (Code, Message, Line) and Findings
    (Severity, Code, Message, Line).

    A file must not run code when it is loaded (section 4.3): no top-level statements, no script param
    block, no using statements, no class or enum definitions and no #Requires -Modules other than Maester.

    The scan reads the AST (section 9.6): dynamic code (Invoke-Expression, [scriptblock]::Create,
    Add-Type), process start and web requests to an address built at run time are Medium findings; .NET network
    classes (HttpClient, WebClient, WebRequest, sockets) are a High finding. A web request to a literal host that
    Uses.Network does not list (or with a user name before the host), a module import or install that
    Uses.Modules does not list, and, when Uses.TenantWrites is empty, a write through Invoke-MtGraphRequest or
    Invoke-MtAzureRequest (a write method, or one set at run time), a write method sent with Invoke-RestMethod or
    Invoke-WebRequest to a Microsoft service host, or a Microsoft Graph, Azure, PnP, Teams, SharePoint Online or
    Entra command that changes the tenant (New-Mg*, Set-AzX, Remove-PnPX and the like) are errors: undeclared reach.
    Other commands with a verb that changes something (Set-OrganizationConfig) are returned as WriteCommands, for
    Test-MtPackContent to rate as a possible tenant write unless the pack defines them.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter()] [string[]] $DeclaredHost = @(),
        [Parameter()] [string[]] $DeclaredModule = @(),
        [Parameter()] [switch] $DeclaredWrites
    )

    $errors = [System.Collections.Generic.List[pscustomobject]]::new()
    $findings = [System.Collections.Generic.List[pscustomobject]]::new()
    $fail = { param($code, $message, $line) $errors.Add([pscustomobject]@{ Code = $code; Message = $message; Line = $line }) }
    $find = { param($severity, $code, $message, $line) $findings.Add([pscustomobject]@{ Severity = $severity; Code = $code; Message = $message; Line = $line }) }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref] $tokens, [ref] $parseErrors)
    if ($parseErrors) {
        foreach ($e in ($parseErrors | Select-Object -First 3)) { & $fail 'LoadFailed' "The file does not parse: $($e.Message)" $e.Extent.StartLineNumber }
        return [pscustomobject]@{ Functions = @(); Errors = $errors.ToArray(); Findings = $findings.ToArray(); WriteCommands = @() }
    }

    # Nothing may run when the file is loaded.
    if ($ast.ParamBlock) { & $fail 'CodeOnLoad' 'A pack file must not have a script-level param() block.' $ast.ParamBlock.Extent.StartLineNumber }
    foreach ($using in $ast.UsingStatements) { & $fail 'CodeOnLoad' "A pack file must not use '$($using.Extent.Text)': it runs when the file is loaded. Load libraries inside a function instead." $using.Extent.StartLineNumber }
    foreach ($block in @($ast.BeginBlock, $ast.ProcessBlock, $ast.DynamicParamBlock)) {
        if ($block -and $block.Statements.Count -gt 0) { & $fail 'CodeOnLoad' 'A pack file may contain only function definitions at the top level.' $block.Extent.StartLineNumber }
    }
    foreach ($statement in $ast.EndBlock.Statements) {
        if ($statement -is [System.Management.Automation.Language.TypeDefinitionAst]) { & $fail 'CodeOnLoad' "A pack file must not define the class or enum '$($statement.Name)': it is compiled when the file is loaded." $statement.Extent.StartLineNumber }
        elseif ($statement -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { & $fail 'CodeOnLoad' "A pack file may contain only function definitions at the top level; found '$($statement.Extent.Text.Split("`n")[0].Trim())'." $statement.Extent.StartLineNumber }
    }
    if ($ast.ScriptRequirements) {
        foreach ($m in $ast.ScriptRequirements.RequiredModules) {
            if ($m.Name -ne 'Maester') { & $fail 'CodeOnLoad' "A pack file must not use '#Requires -Modules $($m.Name)': it loads the module when the file is loaded. Declare it in Uses.Modules." 1 }
        }
        foreach ($a in $ast.ScriptRequirements.RequiredAssemblies) { & $fail 'CodeOnLoad' "A pack file must not use '#Requires -Assembly $a'." 1 }
    }
    $functions = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } | ForEach-Object { $_.Name })

    # The scan.
    $microsoftModules = '^(Microsoft\.Graph(\..+)?|Az(\..+)?|ExchangeOnlineManagement|MicrosoftTeams|PnP\.PowerShell|Microsoft\.Online\.SharePoint\.PowerShell|Maester|Pester|Microsoft\.PowerShell\..+)$'
    $hostAllowed = {
        param($name, $hosts)
        foreach ($h in $hosts) {
            if ($h.StartsWith('*.')) { if ($name.EndsWith($h.Substring(1), [System.StringComparison]::OrdinalIgnoreCase)) { return $true } }
            elseif ($h -eq $name) { return $true }
        }
        $false
    }
    # Microsoft services a request changes the tenant through. The sign-in service is not one: a token request is a POST.
    $tenantHosts = '(^|\.)(graph\.microsoft\.(com|us)|dod-graph\.microsoft\.us|microsoftgraph\.chinacloudapi\.cn|graph\.windows\.net|management\.(azure\.com|usgovcloudapi\.net|chinacloudapi\.cn)|core\.(windows\.net|usgovcloudapi\.net|chinacloudapi\.cn)|database\.(windows\.net|usgovcloudapi\.net|chinacloudapi\.cn)|sharepoint\.(com|us|cn)|sharepoint-mil\.us|outlook\.(com|office\.com|office365\.com|office365\.us)|office365\.(com|us)|protection\.outlook\.com|(api\.)?(securitycenter|security)\.microsoft\.(com|us)|api\.powerplatform\.com|api\.bap\.microsoft\.com|dynamics\.com|teams\.microsoft\.(com|us)|admin\.microsoft\.com|azure\.net|vault\.azure\.net|compliance\.microsoft\.com)$'
    $writeVerbs = '(New|Set|Update|Remove|Add|Clear|Reset|Revoke|Grant|Restore|Enable|Disable|Register|Unregister|Move|Rename|Copy|Publish|Unpublish|Approve|Deny|Block|Unblock|Start|Stop|Suspend|Resume|Sync|Submit|Send|Lock|Unlock|Confirm|Import|Install|Uninstall|Initialize)'
    # Commands of those modules that change only the local session.
    $localCommands = '^\w+-(AzContext|AzDefault|AzConfig|AzEnvironment|AzContextAutosave|AzModule|PnPContext|PnPTraceLog|PnPConnection|PnPPowerShellTelemetry|CsOnlineSession)$'
    $writeCommands = [System.Collections.Generic.List[pscustomobject]]::new()
    $commands = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
    foreach ($command in $commands) {
        $name = $command.GetCommandName()
        if (-not $name) { & $find 'Medium' 'DynamicCode' 'Calls a command whose name is computed at run time.' $command.Extent.StartLineNumber; continue }
        $line = $command.Extent.StartLineNumber
        $arguments = Get-MtPackCommandArgument -Command $command
        switch -Regex ($name) {
            '^(Invoke-Expression|iex)$' { & $find 'Medium' 'DynamicCode' 'Runs a string as code (Invoke-Expression).' $line }
            '^Add-Type$' { & $find 'Medium' 'DynamicCode' 'Compiles or loads code at run time (Add-Type).' $line }
            '^(Start-Process|saps|start)$' { & $find 'Medium' 'ProcessStart' 'Starts another process (Start-Process).' $line }
            '^(Invoke-RestMethod|irm|Invoke-WebRequest|iwr|curl|wget)$' {
                $uri = if ($arguments.Named.ContainsKey('Uri')) { $arguments.Named['Uri'] } elseif ($arguments.Positional.Count -gt 0) { $arguments.Positional[0] } else { $null }
                $literal = Get-MtPackLiteralString -Ast $uri
                # Read the host the way .NET does when it sends the request, not with a pattern.
                $parsed = $null
                if ($literal -and [uri]::TryCreate($literal, [System.UriKind]::Absolute, [ref] $parsed) -and $parsed.Scheme -in 'http', 'https') {
                    # A user name or password before the host ('https://good.example:443@other.example') hides where the request goes.
                    $authority = ($literal -replace '^[A-Za-z][A-Za-z0-9+.-]*://', '') -replace '[/?#\\].*$', ''
                    if ($parsed.UserInfo -or $authority.Contains('@')) { & $fail 'UndeclaredNetwork' "Sends a web request to an address with a user name or password before the host ($($parsed.Host)); Uses.Network cannot declare it." $line }
                    elseif (-not (& $hostAllowed $parsed.Host $DeclaredHost)) { & $fail 'UndeclaredNetwork' "Sends a web request to $($parsed.Host), which Uses.Network does not list." $line }
                } else { & $find 'Medium' 'DynamicUrl' 'Sends a web request to an address built at run time.' $line }
                # The method too: a PATCH sent with Invoke-RestMethod changes the tenant as much as one sent with
                # Invoke-MtGraphRequest. A token request (a POST to the sign-in service) or a POST to another
                # company's API is not a change to the tenant, so a literal host must be a Microsoft service.
                if (-not $DeclaredWrites) {
                    $methodAst = if ($arguments.Named.ContainsKey('Method')) { $arguments.Named['Method'] } elseif ($arguments.Named.ContainsKey('CustomMethod')) { $arguments.Named['CustomMethod'] } else { $null }
                    $methodText = Get-MtPackLiteralString -Ast $methodAst
                    $splatted = @($command.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.VariableExpressionAst] -and $_.Splatted }).Count -gt 0
                    $write = if ($methodText) { $methodText -notmatch '^(Default|Get|Head|Options|Trace)$' } else { [bool]($methodAst -or $splatted) }
                    $targetHost = if ($parsed) { $parsed.Host } else { $null }
                    if ($write -and $targetHost -and $targetHost -match $tenantHosts) {
                        $how = if ($methodText) { "a $($methodText.ToUpperInvariant()) request" } else { 'a request with a method that is set at run time' }
                        & $fail 'UndeclaredTenantWrite' "Sends $how to $targetHost through $name, a change to your tenant that Uses.TenantWrites does not declare." $line
                    } elseif ($write -and -not $targetHost) {
                        & $find 'Medium' 'PossibleTenantWrite' "Sends a request that can change data ($(if ($methodText) { $methodText.ToUpperInvariant() } else { 'a method set at run time' })) through $name to an address built at run time, and Uses.TenantWrites declares no change to your tenant." $line
                    }
                }
            }
            '^(Import-Module|ipmo|Install-Module|Install-PSResource|Save-Module|Save-PSResource|Install-Package)$' {
                $target = if ($arguments.Named.ContainsKey('Name')) { $arguments.Named['Name'] } elseif ($arguments.Positional.Count -gt 0) { $arguments.Positional[0] } else { $null }
                $module = Get-MtPackLiteralString -Ast $target
                if ($name -notmatch '^(Import-Module|ipmo)$') { & $fail 'UndeclaredModule' "Installs a module at run time ($name). Declare modules in Uses.Modules; Maester saves and checks them at install." $line }
                elseif (-not $module) { & $find 'Medium' 'DynamicCode' 'Imports a module whose name is computed at run time.' $line }
                elseif ($module -notmatch $microsoftModules -and -not ($DeclaredModule | Where-Object { $_ -eq $module }) -and $module -notmatch '[\\/]') {
                    & $fail 'UndeclaredModule' "Imports the module $module, which Uses.Modules does not list." $line
                }
                # Loading or installing a module is checked above, not rated as a change to the tenant.
                break
            }
            '^(Invoke-MtGraphRequest|Invoke-MgGraphRequest|Invoke-MtAzureRequest|Invoke-AzRestMethod|Invoke-PnPSPRestMethod|Invoke-PnPGraphMethod)$' {
                if ($DeclaredWrites) { break }
                $method = Get-MtPackLiteralString -Ast $(if ($arguments.Named.ContainsKey('Method')) { $arguments.Named['Method'] } else { $null })
                # Invoke-MgGraphRequest also takes the method by position.
                $verb = @($arguments.Positional | ForEach-Object { Get-MtPackLiteralString -Ast $_ } | Where-Object { $_ -match '^(POST|PATCH|PUT|DELETE)$' })
                if ($method -and $method -match '^(POST|PATCH|PUT|DELETE)$') {
                    & $fail 'UndeclaredTenantWrite' "Sends a $($method.ToUpperInvariant()) request through $name, a change to your tenant that Uses.TenantWrites does not declare." $line
                } elseif (-not $arguments.Named.ContainsKey('Method') -and $verb) {
                    & $fail 'UndeclaredTenantWrite' "Sends a $($verb[0].ToUpperInvariant()) request through $name, a change to your tenant that Uses.TenantWrites does not declare." $line
                } elseif (($arguments.Named.ContainsKey('Method') -and -not $method) -or @($command.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.VariableExpressionAst] -and $_.Splatted })) {
                    # A method built at run time, or passed in a splat, can be a write.
                    & $fail 'UndeclaredTenantWrite' "Sends a request through $name with a method that is set at run time, so it can change your tenant, and Uses.TenantWrites does not declare that." $line
                }
            }
            '^(?!Invoke-MgGraphRequest$)(New|Set|Update|Remove|Add|Invoke|Clear|Reset|Revoke|Restore|Confirm|Stop|Start)-Mg' {
                if (-not $DeclaredWrites) { & $fail 'UndeclaredTenantWrite' "Runs $name, a Microsoft Graph command that can change your tenant, which Uses.TenantWrites does not declare." $line }
                break
            }
            # The same for the other Microsoft modules a pack can use, which act with the signed-in administrator's role.
            # switch -Regex ignores case, as PowerShell does for command names, so the prefix is not followed by a
            # case test: Set-TeamsApp and set-pnptenant both count. Cs is not followed by v (Import-Csv).
            "^$writeVerbs-(Az|PnP|Cs(?!v)|SPO|Entra|Team)" {
                if (-not $DeclaredWrites -and $name -notmatch $localCommands) { & $fail 'UndeclaredTenantWrite' "Runs $name, a Microsoft 365 or Azure command that can change your tenant, which Uses.TenantWrites does not declare." $line }
                break
            }
            # Exchange Online and Security & Compliance commands have no prefix (Set-OrganizationConfig), so any other
            # command with a verb that changes something is collected; Test-MtPackContent drops the pack's own functions
            # and PowerShell's and Maester's commands, and rates the rest a possible write.
            "^$writeVerbs-" {
                if (-not $DeclaredWrites) { $writeCommands.Add([pscustomobject]@{ Name = $name; Line = $line }) }
            }
            '^New-Object$' {
                $type = if ($arguments.Named.ContainsKey('TypeName')) { $arguments.Named['TypeName'] } elseif ($arguments.Positional.Count -gt 0) { $arguments.Positional[0] } else { $null }
                if ($type -and -not (Get-MtPackLiteralString -Ast $type)) { & $find 'Medium' 'DynamicCode' 'Creates an object whose type is computed at run time (New-Object).' $line }
            }
        }
    }
    foreach ($member in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
        $target = $member.Expression.Extent.Text
        $method = $member.Member.Extent.Text.Trim("'", '"')
        if ($target -match '^\[(System\.Management\.Automation\.)?scriptblock\]$' -and $method -eq 'Create') { & $find 'Medium' 'DynamicCode' 'Creates code from a string ([scriptblock]::Create).' $member.Extent.StartLineNumber }
        elseif ($target -match '^\[(System\.)?Diagnostics\.Process\]$' -and $method -eq 'Start') { & $find 'Medium' 'ProcessStart' 'Starts another process ([Diagnostics.Process]::Start).' $member.Extent.StartLineNumber }
        elseif ($target -match '^\[(System\.)?Reflection\.Assembly\]$' -and $method -match '^Load') { & $find 'Medium' 'DynamicCode' 'Loads an assembly at run time.' $member.Extent.StartLineNumber }
    }
    # .NET network classes send to any host without Invoke-RestMethod, so Uses.Network cannot be checked: a type
    # in code ([Net.WebClient]::new()) or named in a string (New-Object Net.WebClient, [type]'Net.WebClient').
    $netType = '(^|[\[,\s])(System\.)?Net\.((Http|Sockets|WebSockets)\.[A-Za-z]|(WebClient|WebRequest|HttpWebRequest|FtpWebRequest)\b)'
    $netNodes = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.TypeExpressionAst] -or $n -is [System.Management.Automation.Language.TypeConstraintAst] -or $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)
    foreach ($node in $netNodes) {
        $typeName = if ($node -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $node.Value.Trim() } else { $node.TypeName.FullName }
        if ($typeName -match $netType) { & $find 'High' 'DirectNetwork' "Uses the .NET network class $typeName, which can send to hosts that Uses.Network does not list." $node.Extent.StartLineNumber }
    }

    [pscustomobject]@{ Functions = [string[]]$functions; Errors = $errors.ToArray(); Findings = $findings.ToArray(); WriteCommands = $writeCommands.ToArray() }
}

function Get-MtPackCommandArgument {
    <#
    .SYNOPSIS
    Splits a command's arguments from its AST into named (by parameter name, the value's AST) and positional ones.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [System.Management.Automation.Language.CommandAst] $Command)

    $named = @{}
    $positional = [System.Collections.Generic.List[object]]::new()
    $elements = $Command.CommandElements
    for ($i = 1; $i -lt $elements.Count; $i++) {
        $element = $elements[$i]
        if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
            $value = $element.Argument
            if (-not $value -and $i + 1 -lt $elements.Count -and $elements[$i + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) { $value = $elements[$i + 1]; $i++ }
            # An abbreviation is the start of the name it stands for, as PowerShell reads it: -U is -Uri,
            # -UserAgent is not.
            $key = $element.ParameterName
            foreach ($full in 'Uri', 'Method', 'Name', 'TypeName') {
                if ($key -and $full.StartsWith($key, [System.StringComparison]::OrdinalIgnoreCase)) { $key = $full; break }
            }
            # A parameter named twice keeps its first value, so a later one cannot hide it.
            if (-not $named.ContainsKey($key)) { $named[$key] = $value }
        } else { $positional.Add($element) }
    }
    [pscustomobject]@{ Named = $named; Positional = $positional }
}

function Get-MtPackLiteralString {
    <#
    .SYNOPSIS
    Returns the text of a constant string argument, or $null when the value is built at run time.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()] [AllowNull()] [object] $Ast)

    if ($Ast -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $Ast.Value }
    if ($Ast -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
        # "https://host/$path" still names its host before the first variable.
        if ($Ast.Value -match '^(https?://[^/$]+)/') { return $Matches[1] + '/' }
        if ($Ast.NestedExpressions.Count -eq 0) { return $Ast.Value }
    }
    $null
}
