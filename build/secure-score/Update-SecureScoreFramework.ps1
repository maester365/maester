<#
.SYNOPSIS
    Writes the Microsoft Secure Score framework file from the improvement actions Microsoft Graph lists.

.DESCRIPTION
    Microsoft Secure Score lists its improvement actions as secureScoreControlProfiles in Microsoft Graph
    (GET /security/secureScoreControlProfiles, permission SecurityEvents.Read.All). This script reads that list and
    writes the catalogue of the Secure Score suite:

      tests/secure-score/frameworks/secure-score.json   every improvement action: Id (the profile id, which MT.1264
                                                        joins to the controlName of a tenant's score), Service and
                                                        Category (the profile's service and controlCategory), and
                                                        Upstream.Status: Deprecated when Microsoft marks the profile
                                                        deprecated, otherwise Current

    It also writes the version into tests/secure-score/suite.json. Only identifiers and facts are written, never
    the title or the text of an action.

    Microsoft Graph lists every action available to the tenant, scored or not, while MT.1264 reports only the
    actions a tenant is scored on. An action Microsoft marks deprecated stays in the list with Upstream.Status
    Deprecated, because a test may still name it; MT.1264 leaves it out. Run the script when Microsoft adds or retires actions, then run the unit tests:
    a Control that names an action the new list no longer has fails them. The request goes to the Microsoft Graph
    endpoint of the current connection. Microsoft documents that Secure Score shows the actions of the products the
    tenant has a license for, so run it in a tenant licensed for the products the catalogue covers.

    With -ChangesPath the script reads no tenant: it applies a list of new and retired actions to the current file
    and keeps every other action. That is how the monthly comparison described in tests/secure-score/README.md
    reaches this repository.

    Nothing is written when the list cannot be read, holds fewer actions than -MinimumCount, or has an ID that a
    Control value cannot hold.

.EXAMPLE
    Connect-MgGraph -Scopes SecurityEvents.Read.All
    ./build/secure-score/Update-SecureScoreFramework.ps1

    Reads the list from Microsoft Graph and rewrites the framework file and the version in suite.json.

.EXAMPLE
    ./build/secure-score/Update-SecureScoreFramework.ps1 -SourcePath ./profiles.json -Date 2026-12-09

    Reads the list from a file saved from the same request, as an array of profiles or as the response with value.

.EXAMPLE
    ./build/secure-score/Update-SecureScoreFramework.ps1 -ChangesPath ./changes.json

    Adds the actions under new to the current file and marks those under retired as Deprecated.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Build script output for the console')]
[CmdletBinding(DefaultParameterSetName = 'List')]
param(
    # A JSON file with the profiles, saved from GET /security/secureScoreControlProfiles. Read from Microsoft Graph when omitted.
    [Parameter(ParameterSetName = 'List')]
    [string] $SourcePath,

    # A JSON file with the changes to apply to the current file: { "new": [...], "retired": [...] }, where each action
    # has Id, Service, Category and Status (Current or Deprecated).
    [Parameter(Mandatory, ParameterSetName = 'Changes')]
    [string] $ChangesPath,

    # The day the list was read, written into the version. Today (UTC) when omitted.
    [ValidatePattern('^\d{4}-\d{2}-\d{2}$')]
    [string] $Date = [datetime]::UtcNow.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture),

    # The folder of the Secure Score suite, with its suite.json.
    [string] $SuitePath = "$PSScriptRoot/../../tests/secure-score",

    # Fewer actions than this means the list was not read in full, so nothing is written.
    [int] $MinimumCount = 300
)

$ErrorActionPreference = 'Stop'
# .NET resolves a relative path against the process's folder, not the PowerShell location.
$SuitePath = (Resolve-Path -LiteralPath $SuitePath).Path

if ($ChangesPath) {
    $changes = Get-Content -LiteralPath $ChangesPath -Raw | ConvertFrom-Json
    $new = @($changes.new | Where-Object { $_ })
    $retired = @($changes.retired | Where-Object { $_ })
    if (-not $new -and -not $retired) { Write-Host 'No new or retired improvement actions. Nothing was written.'; return }

    foreach ($action in $new) {
        if (-not $action.Service -or -not $action.Category -or $action.Status -cnotin 'Current', 'Deprecated') { throw "The new improvement action '$($action.Id)' needs a Service, a Category and a Status of Current or Deprecated. Nothing was written." }
    }
    $current = @((Get-Content -LiteralPath (Join-Path $SuitePath 'frameworks/secure-score.json') -Raw | ConvertFrom-Json).Requirements)
    if ($retired | Where-Object { -not $_.Id }) { throw 'A retired improvement action has no Id. Nothing was written.' }
    $unknown = @($retired.Id | Where-Object { $_ -cnotin $current.Id })
    if ($unknown) { throw "The catalogue does not have these retired improvement actions: $($unknown -join ', '). Nothing was written." }

    # The shape Microsoft Graph returns, so the checks and the output below are the same for both sources.
    $profiles = @(
        foreach ($entry in $current) { [pscustomobject]@{ id = $entry.Id; service = $entry.Service; controlCategory = $entry.Category; deprecated = $entry.Upstream.Status -eq 'Deprecated' -or $entry.Id -cin $retired.Id } }
        foreach ($action in $new) { [pscustomobject]@{ id = $action.Id; service = $action.Service; controlCategory = $action.Category; deprecated = $action.Status -eq 'Deprecated' } }
    )
} elseif ($SourcePath) {
    $content = Get-Content -LiteralPath $SourcePath -Raw | ConvertFrom-Json
    $profiles = @(if ($content.PSObject.Properties['value']) { $content.value } else { $content })
} else {
    if (-not (Get-Command Invoke-MgGraphRequest -ErrorAction SilentlyContinue)) { throw 'Invoke-MgGraphRequest is not available. Install Microsoft.Graph.Authentication and run Connect-MgGraph -Scopes SecurityEvents.Read.All.' }
    $profiles = [System.Collections.Generic.List[object]]::new()
    # Relative, so the request goes to the Graph endpoint of the connection's cloud. nextLink is the full URL Graph returns.
    $uri = '/v1.0/security/secureScoreControlProfiles'
    while ($uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject
        foreach ($item in @($page.value)) { $profiles.Add($item) }
        $uri = if ($page.PSObject.Properties['@odata.nextLink']) { $page.'@odata.nextLink' } else { $null }
    }
}

if ($profiles.Count -lt $MinimumCount) { throw "Read $($profiles.Count) improvement actions, fewer than $MinimumCount. Nothing was written." }

# An ID becomes the second part of a Control value, <framework-key>:<id>, which holds no space or comma.
$seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($p in $profiles) {
    $id = [string]$p.id
    if ($id -notmatch '^[^\s,]+$') { throw "The improvement action '$id' has an ID that a Control value cannot hold. Nothing was written." }
    if (-not $seen.Add($id)) { throw "The improvement action '$id' is listed more than once. Nothing was written." }
}

$requirements = @($profiles | Sort-Object -Property @{ Expression = { [string]$_.id } } -Culture 'en-US' | ForEach-Object {
        [ordered]@{
            Id       = [string]$_.id
            Service  = [string]$_.service
            Category = [string]$_.controlCategory
            # Where the action stands upstream, the fact the CISA file uses for the same purpose.
            Upstream = [ordered]@{ Status = if ($_.deprecated -eq $true) { 'Deprecated' } else { 'Current' } }
        }
    })

$version = "Microsoft Graph secureScoreControlProfiles, $Date"
$header = [ordered]@{
    Framework = 'secure-score'
    Name      = 'Microsoft Secure Score'
    Version   = $version
    Url       = 'https://learn.microsoft.com/defender-xdr/microsoft-secure-score'
    Note      = "Generated by build/secure-score/Update-SecureScoreFramework.ps1 from the improvement actions Microsoft Graph listed on $Date (GET /security/secureScoreControlProfiles). Each requirement is an improvement action: Id is the profile id, which MT.1264 joins to the controlName of a tenant's score; Service and Category are the profile's service and controlCategory; Upstream.Status is Deprecated when Microsoft marks the profile deprecated. MT.1264 reports only the actions a tenant is scored on."
}

# Check suite.json before writing anything, so a failure leaves both files as they were.
$suiteFile = Join-Path $SuitePath 'suite.json'
$suite = [System.IO.File]::ReadAllText($suiteFile)
$pattern = '("Key": "secure-score", "Version": ")[^"]*(")'
if ($suite -notmatch $pattern) { throw "$suiteFile does not declare the secure-score framework as { `"Key`": `"secure-score`", `"Version`": `"...`" }. Nothing was written." }

# ConvertTo-Json writes the line endings of the platform; the file uses LF everywhere.
$head = (($header | ConvertTo-Json -Depth 3) -replace "`r`n", "`n").TrimEnd().TrimEnd('}').TrimEnd()
# One requirement per line, with a space after each key and between members. ConvertTo-Json escapes a quote inside a
# value, so only a key follows { or , straight after its opening quote: a colon or comma inside a value stays as it is.
$rows = @($requirements | ForEach-Object { '    ' + (($_ | ConvertTo-Json -Depth 3 -Compress) -replace '(?<=[{,])"(\w+)":', '"$1": ' -replace ',(?="\w+": )', ', ') })
$file = Join-Path $SuitePath 'frameworks/secure-score.json'
$null = New-Item -Path (Split-Path $file -Parent) -ItemType Directory -Force
[System.IO.File]::WriteAllText($file, "$head,`n  `"Requirements`": [`n$($rows -join ",`n")`n  ]`n}`n", [System.Text.UTF8Encoding]::new($false))
Write-Host "Wrote $file ($($requirements.Count) improvement actions)"

[System.IO.File]::WriteAllText($suiteFile, ($suite -replace $pattern, "`${1}$version`${2}"), [System.Text.UTF8Encoding]::new($false))
Write-Host "Wrote the version to $suiteFile"
