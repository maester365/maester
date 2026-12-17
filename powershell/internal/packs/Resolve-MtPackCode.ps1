function Resolve-MtPackCode {
    <#
    .SYNOPSIS
    Turns the code of a pack, such as VBR or CNT.GWS, into the source Install-MtPack installs it from.

    .DESCRIPTION
    Install-MtPack takes a pack's code as well as its repository (issue #2887). Returns $null when -Source is
    not a code: anything with a slash, a folder that exists, or the Id of a pack that ships with Maester, which
    ConvertFrom-MtPackSource already reads. Otherwise the code is looked up, in this order:

    1. a pack that ships with Maester (ZTA gives maester.zero-trust-assessment);
    2. a pack in -Lock, installed before, which is installed again from the source it came from;
    3. the index of packs.maester.cloud (Index.Url in assets/MaesterPackTrust.json). The site gives each code
       to one repository owner when the pack is published, so a code names one pack there. The whole index is
       downloaded, so the code that was asked for is not sent. Only a GitHub repository is accepted from it.

    Returns Code (in capitals), Source, From (BuiltIn, Lock or Index) and Id (the pack's Id when it is built in or
    installed, so Install-MtPack replaces that lock entry and not another pack from the same repository). Throws when the code is not found or
    the index cannot be read, and says to install the pack by its repository instead.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $Source,

        # The lock file Install-MtPack writes to, for the packs already installed.
        [Parameter()]
        [AllowNull()]
        [object] $Lock
    )

    $text = $Source.Trim()
    # The grammar of a manifest's Code (Read-MtPackManifest).
    if ($text -notmatch '^[A-Za-z][A-Za-z0-9]{1,9}(\.[A-Za-z][A-Za-z0-9]{1,9}){0,2}$') { return $null }
    if (Test-Path -LiteralPath $text -PathType Container) { return $null }
    if (Get-MtBuiltInPack | Where-Object { $_.Id -eq $text }) { return $null }

    $code = $text.ToUpperInvariant()
    $found = { param($s, $from, $id) [pscustomobject]@{ Code = $code; Source = $s; From = $from; Id = $id } }

    $builtIn = Get-MtBuiltInPack | Where-Object { $_.Manifest -and [string]$_.Manifest.Code -eq $code } | Select-Object -First 1
    if ($builtIn) { return & $found $builtIn.Id 'BuiltIn' $builtIn.Id }

    $installed = @($Lock.Packs) | Where-Object { $_ -and $_.PSObject.Properties['Code'] -and [string]$_.Code -eq $code -and $_.Source -and $_.Source -ne 'builtin' } | Select-Object -First 1
    if ($installed) { return & $found ([string]$installed.Source) 'Lock' ([string]$installed.Id) }

    $url = (Get-MtPackTrust).Index.Url
    $instead = 'Install it by its repository instead, such as Install-MtPack owner/repo.'
    if (-not $url) { throw "Maester has no pack index to look up the code '$code' in. $instead" }
    Write-MtPackProgress "Looking up the pack $code on $(([uri]$url).Host)"
    try {
        $index = Invoke-RestMethod -Uri $url -TimeoutSec 15 -Headers @{ 'User-Agent' = 'Maester' } -ErrorAction Stop
    } catch {
        throw "Could not look up the pack code '$code' on $(([uri]$url).Host): $(ConvertTo-MtPackSafeText -Text $_.Exception.Message -MaxLength 200). $instead"
    }

    $rows = @(@($index.Packs) | Where-Object { $_ -and $_.PSObject.Properties['Code'] -and ([string]$_.Code).ToUpperInvariant() -eq $code })
    $site = "https://$(([uri]$url).Host)"
    if ($rows.Count -eq 0) { throw "No pack with the code '$code' is listed on $site. $instead" }
    if ($rows.Count -gt 1) { throw "More than one pack has the code '$code' on $site. $instead" }
    $row = $rows[0]

    # The index is read from the network: accept only a GitHub owner/repo[/folder], which ConvertFrom-MtPackSource
    # reads as a repository and never as a local folder, a URL or another ref.
    $owner = if ($row.PSObject.Properties['Owner']) { [string]$row.Owner }
    $repo = if ($row.PSObject.Properties['Repo']) { [string]$row.Repo }
    $folder = if ($row.PSObject.Properties['Folder'] -and $row.Folder) { ([string]$row.Folder).Trim('/') }
    $value = if ($owner -and $repo) { "$owner/$repo$(if ($folder) { "/$folder" })" } elseif ($row.PSObject.Properties['Source']) { [string]$row.Source }
    $value = "$value" -replace '^(?:https?://)?github\.com/', ''
    if ($value -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*$' -or @($value.Split('/')) -contains '..') {
        throw "The pack code '$code' on $site does not name a GitHub repository. $instead"
    }
    & $found $value 'Index'
}
