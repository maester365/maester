function Read-AdsecGpoFile {
    <#
    .SYNOPSIS
    Reads one file of a Group Policy object's SYSVOL folder, parsed as an INI file (hashtable of sections),
    XML (XmlDocument), a registry policy file (Registry.pol entries) or CSV (one object per row, such as
    the advanced audit policy in audit.csv). Returns $null when the GPO has no
    such file, and throws when the file is there but cannot be read.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Policy,

        # Path below the GPO's folder, for example 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf'.
        [Parameter(Mandatory)]
        [string] $RelativePath,

        [Parameter(Mandatory)]
        [ValidateSet('Ini', 'Xml', 'RegistryPol', 'Csv')]
        [string] $Format
    )

    $path = Join-Path $Policy.FileSysPath $RelativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    switch ($Format) {
        'Ini' { return (Get-AdsecIniContent -Path $path) }
        'Xml' {
            $document = [System.Xml.XmlDocument]::new()
            $document.XmlResolver = $null
            $document.Load($path)
            return , $document
        }
        'RegistryPol' { return @(ConvertFrom-AdsecRegistryPol -Bytes ([System.IO.File]::ReadAllBytes($path))) }
        'Csv' { return @([System.IO.File]::ReadAllText($path) | ConvertFrom-Csv) }
    }
}

function ConvertFrom-AdsecRegistryPol {
    <#
    .SYNOPSIS
    Parses the bytes of a Registry.pol file (the PReg format of the Group Policy registry extension) into
    entries with Key, ValueName, Type and Value.

    .DESCRIPTION
    After the 8-byte header ('PReg' and version 1), each entry is "[key;value;type;size;data]", with key and
    value as null-terminated UTF-16 strings and the delimiters as UTF-16 characters. REG_DWORD and REG_QWORD
    become numbers, REG_SZ and REG_EXPAND_SZ strings, REG_MULTI_SZ string arrays, and other types stay bytes.
    A value name starting with **del. or **delvals. is a deletion, kept as written.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [byte[]] $Bytes
    )

    if ($Bytes.Length -lt 8 -or [System.Text.Encoding]::ASCII.GetString($Bytes, 0, 4) -ne 'PReg') {
        throw 'Not a registry policy file: the PReg header is missing.'
    }
    $i = 8
    $length = $Bytes.Length

    while ($i + 1 -lt $length) {
        if ($Bytes[$i] -ne 0x5B -or $Bytes[$i + 1] -ne 0) { throw "Registry policy file is malformed at byte $i." }
        $i += 2
        $read = Read-AdsecUtf16String -Bytes $Bytes -Start $i
        $key = $read.Text; $i = $read.Next + 2   # and ;
        $read = Read-AdsecUtf16String -Bytes $Bytes -Start $i
        $valueName = $read.Text; $i = $read.Next + 2   # and ;
        if ($i + 4 -gt $length) { throw 'Registry policy file ends inside an entry.' }
        $type = [System.BitConverter]::ToUInt32($Bytes, $i); $i += 6   # type and ;
        if ($i + 4 -gt $length) { throw 'Registry policy file ends inside an entry.' }
        $size = [System.BitConverter]::ToUInt32($Bytes, $i); $i += 6   # size and ;
        if ($i + $size + 2 -gt $length) { throw 'Registry policy file ends inside an entry.' }
        $data = if ($size -gt 0) { [byte[]]$Bytes[$i..($i + $size - 1)] } else { [byte[]]@() }
        $i += $size + 2   # data and ]

        $value = switch ($type) {
            { $_ -in 1, 2 } { [System.Text.Encoding]::Unicode.GetString($data).TrimEnd([char]0) }
            4 { if ($data.Length -ge 4) { [System.BitConverter]::ToUInt32($data, 0) } else { $null } }
            11 { if ($data.Length -ge 8) { [System.BitConverter]::ToUInt64($data, 0) } else { $null } }
            7 { , @([System.Text.Encoding]::Unicode.GetString($data).TrimEnd([char]0) -split [char]0) }
            default { , $data }
        }
        [pscustomobject]@{ Key = $key; ValueName = $valueName; Type = $type; Value = $value }
    }
}

function Read-AdsecUtf16String {
    <#
    .SYNOPSIS
    Reads a null-terminated UTF-16 string from a byte array at Start. Returns Text and Next, the index just
    past the terminator.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [byte[]] $Bytes,

        [Parameter(Mandatory)]
        [int] $Start
    )

    $i = $Start
    while ($i + 1 -lt $Bytes.Length -and -not ($Bytes[$i] -eq 0 -and $Bytes[$i + 1] -eq 0)) { $i += 2 }
    if ($i + 1 -ge $Bytes.Length) { throw 'Registry policy file ends inside a string.' }
    [pscustomobject]@{ Text = [System.Text.Encoding]::Unicode.GetString($Bytes, $Start, $i - $Start); Next = $i + 2 }
}

function Get-AdsecGpoRegistryValue {
    <#
    .SYNOPSIS
    Returns where a Group Policy object sets one computer registry value: through Administrative Templates
    (Machine\Registry.pol) or Group Policy Preferences (Machine\Preferences\Registry\Registry.xml). Each
    result has Source and Value. Throws when a file is there but cannot be read.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Policy,

        # Key below HKEY_LOCAL_MACHINE, for example 'Software\Policies\Microsoft\Windows NT\DNSClient'.
        [Parameter(Mandatory)]
        [string] $Key,

        [Parameter(Mandatory)]
        [string] $ValueName
    )

    $key = $Key.Trim('\')
    foreach ($entry in @(Read-AdsecGpoFile -Policy $Policy -RelativePath 'Machine\Registry.pol' -Format RegistryPol)) {
        if ($null -eq $entry) { continue }
        if ($entry.Key.Trim('\') -ne $key -or $entry.ValueName -ne $ValueName) { continue }
        [pscustomobject]@{ Source = 'Administrative Templates'; Value = $entry.Value }
    }

    $xml = Read-AdsecGpoFile -Policy $Policy -RelativePath 'Machine\Preferences\Registry\Registry.xml' -Format Xml
    if ($null -eq $xml) { return }
    foreach ($item in $xml.SelectNodes('//Registry')) {
        if ($item.GetAttribute('disabled') -eq '1') { continue }
        $properties = $item.SelectSingleNode('Properties')
        if ($null -eq $properties) { continue }
        if ($properties.GetAttribute('action') -eq 'D') { continue }
        if ($properties.GetAttribute('hive') -ne 'HKEY_LOCAL_MACHINE') { continue }
        if ($properties.GetAttribute('key').Trim('\') -ne $key -or $properties.GetAttribute('name') -ne $ValueName) { continue }
        $raw = $properties.GetAttribute('value')
        $value = if ($properties.GetAttribute('type') -eq 'REG_DWORD') {
            $number = [uint32]0
            if ([uint32]::TryParse($raw, [System.Globalization.NumberStyles]::HexNumber, [cultureinfo]::InvariantCulture, [ref]$number)) { $number } else { $raw }
        } else { $raw }
        [pscustomobject]@{ Source = 'Group Policy Preferences'; Value = $value }
    }
}

function Get-AdsecGpoPreferenceItem {
    <#
    .SYNOPSIS
    Returns the enabled items of one Group Policy Preferences file of a GPO, from both its computer and its
    user side: each with Scope (Computer or User), Element (the item's XML element) and Properties (its
    Properties element). Items whose action is Delete are left out. Throws when a file cannot be read.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject] $Policy,

        # The preference folder and file, for example 'ScheduledTasks\ScheduledTasks.xml'.
        [Parameter(Mandatory)]
        [string] $File,

        # The item element names, for example 'Task', 'TaskV2', 'ImmediateTask', 'ImmediateTaskV2'.
        [Parameter(Mandatory)]
        [string[]] $Element
    )

    foreach ($scope in @(@{ Name = 'Computer'; Folder = 'Machine' }, @{ Name = 'User'; Folder = 'User' })) {
        $xml = Read-AdsecGpoFile -Policy $Policy -RelativePath "$($scope.Folder)\Preferences\$File" -Format Xml
        if ($null -eq $xml) { continue }
        $xpath = ($Element | ForEach-Object { "//$_" }) -join ' | '
        foreach ($node in $xml.SelectNodes($xpath)) {
            if ($node.GetAttribute('disabled') -eq '1') { continue }
            $properties = $node.SelectSingleNode('Properties')
            if ($properties -and $properties.GetAttribute('action') -eq 'D') { continue }
            [pscustomobject]@{ Scope = $scope.Name; Element = $node; Properties = $properties }
        }
    }
}

function Add-AdsecSysvolReadError {
    <#
    .SYNOPSIS
    Records that a GPO from Get-AdsecSysvolPolicy could not be read (its folder, or one of its files): sets
    its ReadError and adds it, once, to a check's list of unreadable GPOs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]] $Unreadable,

        [Parameter(Mandatory)]
        [pscustomobject] $Policy,

        # Why a file could not be read; leave out when the GPO's folder already could not be read.
        [string] $Message
    )

    if ($Message) {
        $Policy.Readable = $false
        $Policy.ReadError = $Message
    }
    if (-not $Unreadable.Contains($Policy)) { $Unreadable.Add($Policy) }
}

function Complete-AdsecSysvolCheck {
    <#
    .SYNOPSIS
    Finishes a check that reads GPO files in SYSVOL: like Complete-AdsecCheck, but when nothing is found and
    some GPOs (or files) could not be read, the result is Investigate, never a pass. The GPOs that could not
    be read are named either way.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $TestId,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Rows = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Unreadable = @(),

        [Parameter(Mandatory)]
        [string] $PassSummary,

        [Parameter(Mandatory)]
        [string] $FailSummary,

        # Extra markdown shown after the summary.
        [string] $Note,

        # What "nothing found" means, for the Investigate result, for example 'No GPO that was read sets ...'.
        [string] $NothingFound = 'Nothing was found in the GPOs that were read',

        # Paths (files or folders outside the GPOs) that could not be checked, each with the reason. Like
        # unreadable GPOs, they turn "nothing found" into Investigate.
        [AllowEmptyCollection()]
        [string[]] $Unchecked = @(),

        # Keep the rows in the order given.
        [switch] $NoSort,

        # What the Unchecked entries are, for the message.
        [string] $UncheckedNoun = 'path(s)'
    )

    $exclusions = Get-AdsecExclusion -TestId $TestId
    $kept = @(foreach ($row in @($Rows | Where-Object { $null -ne $_ })) {
            $ids = if ($row.PSObject.Properties['_Ids']) { @($row._Ids | ForEach-Object { [string]$_ }) } else { @() }
            if ($ids.Count -gt 0 -and (Test-AdsecExcluded -Exclusion $exclusions -Identifier $ids)) { continue }
            $row
        })
    $unread = @($Unreadable | Where-Object { $null -ne $_ })
    $unchecked = @($Unchecked | Where-Object { $_ } | Select-Object -Unique)
    $problems = [System.Collections.Generic.List[string]]::new()
    if ($unread.Count -gt 0) { $problems.Add((Format-AdsecSysvolProblem -Unreadable $unread)) }
    if ($unchecked.Count -gt 0) {
        $shown = @($unchecked | Select-Object -First 10 | ForEach-Object { "- $_" })
        $more = if ($unchecked.Count -gt 10) { "`n- and $($unchecked.Count - 10) more" } else { '' }
        $problems.Add("$($unchecked.Count) $UncheckedNoun could not be checked from here:`n`n$($shown -join "`n")$more")
    }
    $problem = $problems -join "`n`n"

    if ($kept.Count -eq 0 -and $problems.Count -gt 0) {
        $text = "$NothingFound, but not everything could be read."
        if ($Note) { $text += "`n`n$Note" }
        return (Complete-AdsecInvestigate -Reason ($text + "`n`n" + $problem))
    }
    $fullNote = @($Note, $problem) | Where-Object { $_ }
    return (Complete-AdsecCheck -TestId $TestId -Rows $kept -PassSummary $PassSummary -FailSummary $FailSummary -Note ($fullNote -join "`n`n") -NoSort:$NoSort)
}
