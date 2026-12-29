function Get-AdsecEntryId {
    <#
    .SYNOPSIS
    Returns the identifiers an exclusion can match for a directory entry: its distinguished name, SID and
    sAMAccountName (those it has).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [object] $Entry
    )

    $ids = [System.Collections.Generic.List[string]]::new()
    if ($Entry.DistinguishedName) { $ids.Add([string]$Entry.DistinguishedName) }
    if ($Entry.PSObject.Properties['Sid'] -and $Entry.Sid) { $ids.Add([string]$Entry.Sid) }
    elseif ($Entry.PSObject.Properties['objectSid'] -and $Entry.objectSid) {
        $sid = ConvertTo-AdsecSid -Value $Entry.objectSid
        if ($sid) { $ids.Add($sid.Value) }
    }
    if ($Entry.PSObject.Properties['sAMAccountName'] -and $Entry.sAMAccountName) { $ids.Add([string]$Entry.sAMAccountName) }
    if ($Entry.PSObject.Properties['Name'] -and $Entry.Name) { $ids.Add([string]$Entry.Name) }
    return , $ids.ToArray()
}

function New-AdsecAccountRow {
    <#
    .SYNOPSIS
    Builds a result row for a directory entry: Account (its sAMAccountName, or name), the extra columns
    given, in order, then its distinguished name; plus the hidden _Ids that exclusions match.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Entry,

        [System.Collections.IDictionary] $Column = [ordered]@{},

        # The heading of the first column.
        [string] $Label = 'Account',

        [switch] $NoDistinguishedName
    )

    $name = if ($Entry.PSObject.Properties['sAMAccountName'] -and $Entry.sAMAccountName) { [string]$Entry.sAMAccountName }
    elseif ($Entry.PSObject.Properties['Name'] -and $Entry.Name) { [string]$Entry.Name }
    else { [string]$Entry.DistinguishedName }
    $row = [ordered]@{ _Ids = Get-AdsecEntryId -Entry $Entry; $Label = $name }
    foreach ($key in $Column.Keys) { $row[$key] = $Column[$key] }
    if (-not $NoDistinguishedName) { $row['Distinguished name'] = $Entry.DistinguishedName }
    return [pscustomobject]$row
}

function Get-AdsecObjectClass {
    <#
    .SYNOPSIS
    Returns the most specific object class of an entry (the last value of objectClass).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object] $Entry
    )

    if ($null -eq $Entry) { return '' }
    $classes = @($Entry.objectClass)
    if ($classes.Count -eq 0) { return '' }
    return [string]$classes[-1]
}

function Test-AdsecUacFlag {
    <#
    .SYNOPSIS
    Returns $true when an entry's userAccountControl has a flag (for example 0x2, ACCOUNTDISABLE).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object] $Entry,

        [Parameter(Mandatory)]
        [long] $Flag
    )

    if ($null -eq $Entry -or $null -eq $Entry.userAccountControl -or [string]$Entry.userAccountControl -eq '') { return $false }
    return [bool](([long]$Entry.userAccountControl) -band $Flag)
}

function Get-AdsecObjectByRid {
    <#
    .SYNOPSIS
    Returns the object of the connected domain with a relative ID (for example 500, the built-in
    Administrator), with the attributes asked for, or nothing when it is not found.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int] $Rid,

        [string[]] $Attributes = @()
    )

    $context = Get-AdsecLdapContext
    if ($null -eq $context -or $null -eq $context.DomainSid) { return }
    $wanted = @($Attributes + 'objectSid', 'sAMAccountName' | Select-Object -Unique)
    Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(objectSid=$($context.DomainSid.Value)-$Rid)" -Attributes $wanted |
        Select-Object -First 1
}

function Get-AdsecObjectByDn {
    <#
    .SYNOPSIS
    Reads one object by its distinguished name, or returns nothing when it does not exist or cannot be read.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $DistinguishedName,

        [string[]] $Attributes = @()
    )

    try {
        Invoke-AdsecLdapSearch -BaseDN $DistinguishedName -Scope Base -Filter '(objectClass=*)' -Attributes $Attributes -ErrorAction Stop |
            Select-Object -First 1
    } catch {
        Write-Verbose "ADSEC: could not read $DistinguishedName : $($_.Exception.Message)"
    }
}

function Get-AdsecGroupMember {
    <#
    .SYNOPSIS
    Returns the members of a group (by default its direct members) with the attributes asked for.
    Members from other domains show as foreign security principals; Sid is added to each.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $GroupDistinguishedName,

        [string[]] $Attributes = @(),

        # Include members of nested groups as well.
        [switch] $Recurse
    )

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return }
    $escaped = ConvertTo-AdsecLdapFilterValue -Value $GroupDistinguishedName
    $filter = if ($Recurse) { "(memberOf:1.2.840.113556.1.4.1941:=$escaped)" } else { "(memberOf=$escaped)" }
    $wanted = @($Attributes + 'objectSid', 'sAMAccountName', 'objectClass', 'userAccountControl', 'cn' | Select-Object -Unique)
    foreach ($entry in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes $wanted) {
        $sid = ConvertTo-AdsecSid -Value $entry.objectSid
        $entry | Add-Member -NotePropertyName Sid -NotePropertyValue $(if ($sid) { $sid.Value } else { $null }) -Force
        $entry
    }
}

function Get-AdsecSpnHost {
    <#
    .SYNOPSIS
    Returns the host part of a service principal name (service/host[:port][/name]), lower-cased.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Spn
    )

    if (-not $Spn) { return '' }
    $parts = $Spn -split '/'
    if ($parts.Count -lt 2) { return '' }
    return ($parts[1] -split ':')[0].ToLowerInvariant()
}

function Format-AdsecList {
    <#
    .SYNOPSIS
    Joins values for a table cell, showing at most a number of them and how many more there are.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Value,

        [int] $Max = 5
    )

    $items = @($Value | Where-Object { $null -ne $_ -and [string]$_ -ne '' } | ForEach-Object { [string]$_ })
    if ($items.Count -le $Max) { return $items -join ', ' }
    return (($items | Select-Object -First $Max) -join ', ') + " and $($items.Count - $Max) more"
}

function Get-AdsecDnLabel {
    <#
    .SYNOPSIS
    Returns a readable name for a distinguished name: the value of its first RDN, or for a foreign
    security principal (whose RDN is a SID) the name of that SID.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string] $DistinguishedName
    )

    if (-not $DistinguishedName) { return '' }
    if ($DistinguishedName -notmatch '^[A-Za-z]+=((?:\\.|[^,])+)') { return $DistinguishedName }
    $value = $Matches[1] -replace '\\(.)', '$1'
    if ($value -match '^S-1-[\d-]+$') { return Resolve-AdsecSid -Sid $value }
    return $value
}

function Get-AdsecDnBinaryDn {
    <#
    .SYNOPSIS
    Returns the distinguished name part of a DN-binary value (B:<length>:<hex>:<dn>), or the value itself.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Value
    )

    if ($Value -match '^B:\d+:[0-9A-Fa-f]*:(.+)$') { return $Matches[1] }
    return $Value
}
