function Test-GalleryModuleVersion {
    <#
    .SYNOPSIS
    Returns whether the PowerShell Gallery has a version of a module, or $null when the Gallery does not say.
    #>
    [CmdletBinding()]
    [OutputType([Nullable[bool]])]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Version
    )

    $uri = "https://www.powershellgallery.com/api/v2/Packages(Id='$Name',Version='$Version')"
    try {
        $response = Invoke-WebRequest -Uri $uri -SkipHttpErrorCheck -TimeoutSec 60 -ErrorAction Stop
    } catch {
        return $null
    }
    switch ([int]$response.StatusCode) {
        200 { return $true }
        404 { return $false }
        default { return $null }
    }
}

function Publish-GalleryModule {
    <#
    .SYNOPSIS
    Publishes a module to the PowerShell Gallery and tries again when the Gallery refuses the upload.

    .DESCRIPTION
    The Gallery sometimes refuses an upload with 413 (Payload Too Large) and accepts the same package minutes later.
    An upload can also reach the Gallery although the client reports an error, so each failure is followed by a check
    for the version: when it is there, the module is published and nothing is uploaded again. A refused API key is not
    tried again.

    .EXAMPLE
    Publish-GalleryModule -Path ./publish/Maester -Version 3.2.0-preview04 -ApiKey $env:GALLERY_API_KEY
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'CI script that reports to the workflow log.')]
    [CmdletBinding()]
    param(
        # Folder of the built module. Its name is the module's name.
        [Parameter(Mandatory)] [string] $Path,

        # Version in the module's manifest, with its prerelease suffix.
        [Parameter(Mandatory)] [string] $Version,

        [Parameter(Mandatory)] [string] $ApiKey,

        # Seconds to wait after each failed upload. The number of values is the number of uploads.
        [int[]] $DelaySeconds = @(30, 60, 120, 60)
    )

    $name = Split-Path -Path $Path -Leaf
    # A version that was there before this run is not this build, so it must not count as published.
    if (Test-GalleryModuleVersion -Name $name -Version $Version) {
        throw "$name $Version is already on the PowerShell Gallery."
    }

    for ($attempt = 1; $attempt -le $DelaySeconds.Count; $attempt++) {
        try {
            Publish-Module -Path $Path -NuGetApiKey $ApiKey -ErrorAction Stop
            Write-Host "Published $name $Version."
            return
        } catch {
            $failure = $_
        }
        if ("$failure" -match '\b40[13]\s+\(') { throw $failure }

        Write-Host "::warning::Upload $attempt of $($DelaySeconds.Count) of $name $Version failed: $("$failure" -replace '\s+', ' ')"
        # The Gallery needs a moment to list a version that it accepted.
        Start-Sleep -Seconds $DelaySeconds[$attempt - 1]
        if (Test-GalleryModuleVersion -Name $name -Version $Version) {
            Write-Host "$name $Version reached the PowerShell Gallery although the upload reported an error."
            return
        }
    }
    throw $failure
}
