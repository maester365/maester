function Get-AdsecExclusion {
    <#
    .SYNOPSIS
    Returns the objects excluded from one check by the ADSEC.Exclusions setting.

    .DESCRIPTION
    ADSEC.Exclusions is an object keyed by test ID, each value a list of distinguished names, SIDs or
    sAMAccountNames, compared without case:

        "ADSEC.Exclusions": { "ADSEC.1001": [ "CN=Kiosk,OU=Shared,DC=contoso,DC=com" ] }
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [string] $TestId
    )

    $all = Get-MtSetting -Name 'ADSEC.Exclusions' -Default @{}
    if ($null -eq $all) { return @() }
    $value = if ($all -is [System.Collections.IDictionary]) { $all[$TestId] } else { $all.$TestId }
    return @($value | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
}

function Test-AdsecExcluded {
    <#
    .SYNOPSIS
    Returns $true when any of an object's identifiers is in an exclusion list from Get-AdsecExclusion.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string[]] $Exclusion = @(),

        [string[]] $Identifier = @()
    )

    if ($Exclusion.Count -eq 0) { return $false }
    foreach ($id in $Identifier) {
        if ($id -and $Exclusion -contains $id.ToLowerInvariant()) { return $true }
    }
    return $false
}
