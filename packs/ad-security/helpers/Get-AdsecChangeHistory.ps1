function Get-AdsecChangeWindow {
    <#
    .SYNOPSIS
    Returns the change window the change-detection checks look back over: Days (ADSEC.ChangeWindowDays,
    30 by default) and Since, the UTC start of the window.
    #>
    [CmdletBinding()]
    param()

    $days = Get-AdsecSettingNumber -Name 'ADSEC.ChangeWindowDays' -Default 30
    [pscustomobject]@{ Days = $days; Since = [datetime]::UtcNow.AddDays(-$days) }
}

function ConvertTo-AdsecGeneralizedTimeFilter {
    <#
    .SYNOPSIS
    Formats a UTC date as an LDAP generalized time for filters such as (whenChanged>=...).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [datetime] $Date)

    $Date.ToUniversalTime().ToString('yyyyMMddHHmmss', [cultureinfo]::InvariantCulture) + '.0Z'
}

function Get-AdsecAttributeMetadata {
    <#
    .SYNOPSIS
    Returns an object's attribute replication metadata (msDS-ReplAttributeMetaData) as a hashtable keyed
    by lower-case attribute name, each with Version, Changed (UTC) and OriginatingDc. $null when the
    object or its metadata cannot be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $DistinguishedName)

    $entry = Get-AdsecObjectByDn -DistinguishedName $DistinguishedName -Attributes 'msDS-ReplAttributeMetaData'
    if (-not $entry -or $null -eq $entry.'msDS-ReplAttributeMetaData') { return $null }
    $result = @{}
    foreach ($record in ConvertFrom-AdsecReplicationMetadata -Value @($entry.'msDS-ReplAttributeMetaData')) {
        if (-not $record.pszAttributeName) { continue }
        $result[([string]$record.pszAttributeName).ToLowerInvariant()] = [pscustomobject]@{
            Attribute     = [string]$record.pszAttributeName
            Version       = $record.dwVersion
            Changed       = $record.ftimeLastOriginatingChange
            OriginatingDc = Get-AdsecDsaName -DistinguishedName $record.pszLastOriginatingDsaDN
        }
    }
    return $result
}

function Get-AdsecValueMetadata {
    <#
    .SYNOPSIS
    Returns the per-value replication metadata (msDS-ReplValueMetaData) of a linked attribute such as
    member: one object per value, present or removed, with ValueDn, Created, Removed ($null while
    present), Changed, Version and OriginatingDc. Returns $null when the object cannot be read.

    .DESCRIPTION
    Removed values are kept, with their removal time, until the tombstone lifetime has passed. Values
    written before the forest functional level reached Windows Server 2003 have no value metadata.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $DistinguishedName,

        [string] $Attribute = 'member'
    )

    $entry = Get-AdsecObjectByDn -DistinguishedName $DistinguishedName -Attributes 'msDS-ReplValueMetaData'
    if (-not $entry) { return $null }
    # A group that never had members has no value metadata at all.
    if ($null -eq $entry.'msDS-ReplValueMetaData') { return [pscustomobject]@{ Values = @() } }
    $values = @(
        foreach ($record in ConvertFrom-AdsecReplicationMetadata -Value @($entry.'msDS-ReplValueMetaData')) {
            if ([string]$record.pszAttributeName -ne $Attribute) { continue }
            [pscustomobject]@{
                ValueDn       = [string]$record.pszObjectDn
                Created       = $record.ftimeCreated
                Removed       = $record.ftimeDeleted
                Changed       = $record.ftimeLastOriginatingChange
                Version       = $record.dwVersion
                OriginatingDc = Get-AdsecDsaName -DistinguishedName $record.pszLastOriginatingDsaDN
            }
        }
    )
    [pscustomobject]@{ Values = $values }
}

function Get-AdsecDsaName {
    <#
    .SYNOPSIS
    Returns the domain controller name from the DN of its NTDS Settings object, as found in replication
    metadata, noting when that domain controller has since been removed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $DistinguishedName)

    if (-not $DistinguishedName) { return '' }
    $deleted = $DistinguishedName -match '\\0ADEL:'
    if ($DistinguishedName -match '^CN=NTDS Settings[^,]*,CN=([^,]+)') {
        $name = $Matches[1]
        if ($deleted) { return "$name (removed)" }
        return $name
    }
    if ($deleted) { return 'A removed domain controller' }
    return $DistinguishedName
}

function Get-AdsecHiddenCharacter {
    <#
    .SYNOPSIS
    Returns the invisible or look-alike characters in a name, as U+XXXX codes: format characters (zero-width
    and direction controls), control characters, and spaces other than the ordinary space.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowNull()] [AllowEmptyString()] [string] $Text)

    if (-not $Text) { return }
    $spaces = [System.Collections.Generic.HashSet[int]]::new([int[]](0x00A0, 0x115F, 0x1160, 0x1680, 0x180E, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005,
            0x2006, 0x2007, 0x2008, 0x2009, 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x2800, 0x3000, 0x3164, 0xFFA0))
    $found = [System.Collections.Generic.SortedSet[string]]::new()
    foreach ($character in $Text.ToCharArray()) {
        $code = [int]$character
        $category = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($character)
        if ($category -in [System.Globalization.UnicodeCategory]::Format, [System.Globalization.UnicodeCategory]::Control -or $spaces.Contains($code)) {
            [void]$found.Add(('U+{0:X4}' -f $code))
        }
    }
    @($found)
}

function ConvertTo-AdsecNameSkeleton {
    <#
    .SYNOPSIS
    Reduces a name to what a person sees: invisible characters removed, other spaces made ordinary,
    compatibility forms folded (NFKC), white space collapsed, and lower case. Two different names with
    the same skeleton look alike.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $Text)

    if (-not $Text) { return '' }
    $builder = [System.Text.StringBuilder]::new()
    foreach ($character in $Text.ToCharArray()) {
        $category = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($character)
        if ($category -in [System.Globalization.UnicodeCategory]::Format, [System.Globalization.UnicodeCategory]::Control) { continue }
        if ($category -eq [System.Globalization.UnicodeCategory]::SpaceSeparator -or [int]$character -in 0x115F, 0x1160, 0x2800, 0x3164, 0xFFA0) { [void]$builder.Append(' '); continue }
        [void]$builder.Append($character)
    }
    $normal = $builder.ToString().Normalize([System.Text.NormalizationForm]::FormKC)
    # Cyrillic and Greek letters that look like Latin ones.
    $lookAlike = @{
        0x0430 = 'a'; 0x0435 = 'e'; 0x043E = 'o'; 0x0440 = 'p'; 0x0441 = 'c'; 0x0443 = 'y'; 0x0445 = 'x'; 0x0456 = 'i'; 0x0458 = 'j'; 0x0455 = 's'; 0x04BB = 'h'; 0x0501 = 'd'
        0x0410 = 'A'; 0x0412 = 'B'; 0x0415 = 'E'; 0x041A = 'K'; 0x041C = 'M'; 0x041D = 'H'; 0x041E = 'O'; 0x0420 = 'P'; 0x0421 = 'C'; 0x0422 = 'T'; 0x0425 = 'X'; 0x0406 = 'I'; 0x0408 = 'J'; 0x0405 = 'S'
        0x0391 = 'A'; 0x0392 = 'B'; 0x0395 = 'E'; 0x0396 = 'Z'; 0x0397 = 'H'; 0x0399 = 'I'; 0x039A = 'K'; 0x039C = 'M'; 0x039D = 'N'; 0x039F = 'O'; 0x03A1 = 'P'; 0x03A4 = 'T'; 0x03A5 = 'Y'; 0x03A7 = 'X'; 0x03BF = 'o'
    }
    $folded = [System.Text.StringBuilder]::new()
    foreach ($character in $normal.ToCharArray()) { if ($lookAlike.ContainsKey([int]$character)) { [void]$folded.Append($lookAlike[[int]$character]) } else { [void]$folded.Append($character) } }
    $normal = $folded.ToString()
    return ([regex]::Replace($normal, '\s+', ' ')).Trim().ToLowerInvariant()
}

function ConvertTo-AdsecVisibleText {
    <#
    .SYNOPSIS
    Shows the hidden characters in a name as [U+XXXX], so a table cell makes them visible.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $Text)

    if (-not $Text) { return '' }
    $builder = [System.Text.StringBuilder]::new()
    foreach ($character in $Text.ToCharArray()) {
        if (@(Get-AdsecHiddenCharacter -Text ([string]$character)).Count -gt 0) { [void]$builder.Append(('[U+{0:X4}]' -f [int]$character)) }
        else { [void]$builder.Append($character) }
    }
    $builder.ToString()
}

function Get-AdsecDeletedObject {
    <#
    .SYNOPSIS
    Reads a deleted object (a DN in CN=Deleted Objects, with "\0ADEL:<guid>" in its name): its name before
    deletion, SID and deletion time. Returns $null when it cannot be read: reading deleted objects needs
    rights most accounts other than administrators do not have, and it is gone once garbage-collected.
    Cached for the session.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $DistinguishedName)

    $cache = Get-AdsecSessionCache
    if (-not $cache.ContainsKey('DeletedObjects')) { $cache['DeletedObjects'] = @{} }
    $known = $cache['DeletedObjects']
    if ($known.ContainsKey($DistinguishedName)) { return $known[$DistinguishedName] }

    $result = $null
    try {
        $entry = Invoke-AdsecLdapSearch -BaseDN $DistinguishedName -Scope Base -Filter '(objectClass=*)' -IncludeDeleted `
            -Attributes 'sAMAccountName', 'msDS-LastKnownRDN', 'objectSid', 'lastKnownParent', 'msDS-ReplAttributeMetaData' -ErrorAction Stop | Select-Object -First 1
        if ($entry) {
            $deletedAt = $null
            foreach ($record in ConvertFrom-AdsecReplicationMetadata -Value @($entry.'msDS-ReplAttributeMetaData')) {
                if ([string]$record.pszAttributeName -eq 'isDeleted') { $deletedAt = $record.ftimeLastOriginatingChange }
            }
            $result = [pscustomobject]@{
                Name            = if ($entry.sAMAccountName) { [string]$entry.sAMAccountName } elseif ($entry.'msDS-LastKnownRDN') { [string]$entry.'msDS-LastKnownRDN' } else { $null }
                Sid             = if ($entry.objectSid) { (ConvertTo-AdsecSid -Value $entry.objectSid).Value } else { $null }
                DeletedAt       = $deletedAt
                LastKnownParent = [string]$entry.lastKnownParent
            }
        }
    } catch {
        Write-Verbose "Could not read the deleted object $DistinguishedName : $_"
    }
    $known[$DistinguishedName] = $result
    return $result
}

function Get-AdsecMemberInfo {
    <#
    .SYNOPSIS
    Describes the member a value in a group's replication metadata points to: Label (its name, with
    "(deleted <date>)" for a deleted account), IsDeleted, DeletedAt ($null when not deleted or when the
    deleted object could not be read), Readable ($false for a deleted account that could not be read),
    and Ids (DN, name and SID, for exclusions).
    #>
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyString()] [string] $DistinguishedName)

    if ($DistinguishedName -notmatch '\\0ADEL:') {
        $label = if ($DistinguishedName) { Get-AdsecDnLabel -DistinguishedName $DistinguishedName } else { '' }
        return [pscustomobject]@{ Label = $label; IsDeleted = $false; DeletedAt = $null; Readable = $true; Ids = @($DistinguishedName, $label) }
    }
    $fallbackName = if ($DistinguishedName -match '^CN=(.*?)\\0ADEL:') { $Matches[1] } else { $DistinguishedName }
    $deleted = Get-AdsecDeletedObject -DistinguishedName $DistinguishedName
    $name = if ($deleted -and $deleted.Name) { $deleted.Name } else { $fallbackName }
    $when = if ($deleted -and $deleted.DeletedAt) { " $(Format-AdsecDate -Date $deleted.DeletedAt)" } else { '' }
    [pscustomobject]@{
        Label     = "$name (deleted$when)"
        IsDeleted = $true
        DeletedAt = if ($deleted) { $deleted.DeletedAt } else { $null }
        Readable  = $null -ne $deleted
        Ids       = @($DistinguishedName, $name, $fallbackName, $(if ($deleted) { $deleted.Sid })) | Where-Object { $_ }
    }
}
function Get-AdsecMembershipEnd {
    <#
    .SYNOPSIS
    Says why a removed membership ended: 'Removed' (taken out of the group), 'Deleted' (the account was
    deleted, which removes its memberships when the Recycle Bin is off) or 'Unknown' (the account was
    deleted but its deletion time could not be read).

    .DESCRIPTION
    When deletion removes a membership, the removal and the deletion happen together, so a removal within
    two minutes of the deletion counts as caused by it. With the Recycle Bin on, deleting an account keeps
    its memberships (inactive), so a removed value always means it was taken out of the group first.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [datetime] $Removed,

        [Parameter(Mandatory)]
        [pscustomobject] $Member
    )

    if (-not $Member.IsDeleted) { return 'Removed' }
    if ($null -eq $Member.DeletedAt) { return 'Unknown' }
    if ([math]::Abs(($Member.DeletedAt - $Removed).TotalMinutes) -le 2) { return 'Deleted' }
    return 'Removed'
}

function Format-AdsecDuration {
    <#
    .SYNOPSIS
    Formats a duration given in hours for a table cell: "under a minute", "1 minute", "N minutes", or hours
    with one decimal from 60 minutes up.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [double] $Hours)

    $minutes = [math]::Round($Hours * 60)
    if ($minutes -lt 1) { return 'under a minute' }
    if ($minutes -eq 1) { return '1 minute' }
    if ($minutes -lt 60) { return "$minutes minutes" }
    return ('{0:N1} hours' -f $Hours)
}
