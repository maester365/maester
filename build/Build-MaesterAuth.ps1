<#
.SYNOPSIS
    Builds Maester.Auth.dll from src/Maester.Auth and copies it, with the MSAL it needs, to powershell/lib/auth.

.DESCRIPTION
    Maester.Auth is Maester's own sign-in to Exchange Online, Security & Compliance and Teams
    (Connect-Maester -UseRest). Get-MtAuthBroker loads it and its MSAL into a load context of their own.
    The built DLLs are committed so that contributors who do not change it need no .NET SDK.

    Run this script after changing anything under src/Maester.Auth and commit the updated DLLs with the
    source change. With -Verify it builds to a temporary folder and fails when any committed DLL differs.

    Requires the .NET SDK pinned in src/global.json and access to nuget.org for MSAL.

.PARAMETER Verify
    Compares a fresh build with the committed DLLs instead of replacing them. Throws when the bytes differ.

.EXAMPLE
    ./build/Build-MaesterAuth.ps1

    Rebuilds powershell/lib/auth.

.EXAMPLE
    ./build/Build-MaesterAuth.ps1 -Verify

    Fails if the committed DLLs are not the build output of the committed source.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Build script output for the console')]
[CmdletBinding()]
param (
    [Parameter()]
    [switch] $Verify
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath "$PSScriptRoot/..").Path
$project = Join-Path $repoRoot 'src/Maester.Auth/Maester.Auth.csproj'
$committedFolder = Join-Path $repoRoot 'powershell/lib/auth'
$outDir = Join-Path ([System.IO.Path]::GetTempPath()) ("maester-auth-" + [guid]::NewGuid().ToString('n'))
# Get-MtAuthBroker loads exactly these, in this order.
$files = 'System.Formats.Asn1.dll', 'Microsoft.Bcl.Cryptography.dll', 'Microsoft.IdentityModel.Abstractions.dll', 'Microsoft.Identity.Client.dll', 'Maester.Auth.dll'

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw 'The .NET SDK is required to build Maester.Auth. Install the version pinned in src/global.json.'
}

$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'

try {
    Push-Location (Split-Path $project)
    try {
        & dotnet build $project -c Release -o $outDir -nologo -v quiet
        if ($LASTEXITCODE -ne 0) { throw "dotnet build failed with exit code $LASTEXITCODE." }
    } finally {
        Pop-Location
    }

    $extra = @(Get-ChildItem -LiteralPath $outDir -Filter '*.dll' | Where-Object Name -NotIn $files)
    if ($extra) { throw "The build produced DLLs that Get-MtAuthBroker does not load: $($extra.Name -join ', '). Update both lists." }

    if ($Verify) {
        foreach ($file in $files) {
            $committed = Join-Path $committedFolder $file
            if (-not (Test-Path $committed)) { throw "The committed DLL is missing: $committed" }
            $builtHash = (Get-FileHash -LiteralPath (Join-Path $outDir $file) -Algorithm SHA256).Hash
            $committedHash = (Get-FileHash -LiteralPath $committed -Algorithm SHA256).Hash
            if ($builtHash -ne $committedHash) {
                throw "powershell/lib/auth/$file does not match a build of src/Maester.Auth (committed $committedHash, built $builtHash). Run ./build/Build-MaesterAuth.ps1 and commit the DLLs."
            }
        }
        Write-Host 'Maester.Auth DLLs match the source build.'
    } else {
        $null = New-Item -ItemType Directory -Path $committedFolder -Force
        foreach ($file in $files) {
            Copy-Item -LiteralPath (Join-Path $outDir $file) -Destination $committedFolder -Force
            Write-Host "Copied $file (SHA256 $((Get-FileHash -LiteralPath (Join-Path $committedFolder $file) -Algorithm SHA256).Hash))."
        }
    }
} finally {
    Remove-Item -LiteralPath $outDir -Recurse -Force -ErrorAction SilentlyContinue
}
