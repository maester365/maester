function ConvertFrom-AdsecFileTime {
    <#
    .SYNOPSIS
    Converts an Active Directory FILETIME attribute (pwdLastSet, lastLogonTimestamp, accountExpires and
    others) to a UTC date, or $null when it means "never" (0 or the largest 64-bit value).
    #>
    [CmdletBinding()]
    [OutputType([Nullable[datetime]])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object] $Value
    )

    process {
        if ($null -eq $Value -or [string]$Value -eq '') { return $null }
        $ticks = [long]$Value
        if ($ticks -le 0 -or $ticks -eq [long]::MaxValue) { return $null }
        return [datetime]::FromFileTimeUtc($ticks)
    }
}

function ConvertFrom-AdsecGeneralizedTime {
    <#
    .SYNOPSIS
    Converts an LDAP GeneralizedTime value such as 20240131120000.0Z (whenCreated, whenChanged) to a UTC date.
    #>
    [CmdletBinding()]
    [OutputType([Nullable[datetime]])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object] $Value
    )

    process {
        if ($null -eq $Value -or [string]$Value -eq '') { return $null }
        $text = ([string]$Value) -replace '\.\d+', '' -replace 'Z$', ''
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParseExact($text, 'yyyyMMddHHmmss', [cultureinfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal', [ref]$parsed)) {
            return $parsed
        }
        return $null
    }
}

function ConvertTo-AdsecSid {
    <#
    .SYNOPSIS
    Converts objectSid bytes (or a SID string) to a SecurityIdentifier; $null when the value is empty.
    #>
    [CmdletBinding()]
    [OutputType([System.Security.Principal.SecurityIdentifier])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object] $Value
    )

    process {
        if ($null -eq $Value) { return $null }
        if ($Value -is [System.Security.Principal.SecurityIdentifier]) { return $Value }
        if ($Value -is [byte[]]) { return [System.Security.Principal.SecurityIdentifier]::new($Value, 0) }
        if ([string]$Value -match '^S-1-') { return [System.Security.Principal.SecurityIdentifier]::new([string]$Value) }
        return $null
    }
}

function ConvertTo-AdsecGuid {
    <#
    .SYNOPSIS
    Converts objectGUID or schemaIDGUID bytes (or a GUID string) to a Guid; $null when the value is empty.
    #>
    [CmdletBinding()]
    [OutputType([Nullable[guid]])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object] $Value
    )

    process {
        if ($null -eq $Value) { return $null }
        if ($Value -is [guid]) { return $Value }
        if ($Value -is [byte[]] -and $Value.Length -eq 16) { return [guid]::new($Value) }
        $parsed = [guid]::Empty
        if ([guid]::TryParse([string]$Value, [ref]$parsed)) { return $parsed }
        return $null
    }
}

function ConvertTo-AdsecLdapFilterValue {
    <#
    .SYNOPSIS
    Escapes a value for use inside an LDAP search filter (RFC 4515): \ * ( ) and NUL. Byte arrays become
    \xx escapes for every byte, the form needed to match objectGUID or objectSid.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [object] $Value
    )

    process {
        if ($Value -is [byte[]]) {
            return -join ($Value | ForEach-Object { '\{0:x2}' -f $_ })
        }
        $builder = [System.Text.StringBuilder]::new()
        foreach ($c in ([string]$Value).ToCharArray()) {
            switch ($c) {
                '\' { [void]$builder.Append('\5c') }
                '*' { [void]$builder.Append('\2a') }
                '(' { [void]$builder.Append('\28') }
                ')' { [void]$builder.Append('\29') }
                ([char]0) { [void]$builder.Append('\00') }
                default { [void]$builder.Append($c) }
            }
        }
        return $builder.ToString()
    }
}

function ConvertFrom-AdsecReplicationMetadata {
    <#
    .SYNOPSIS
    Parses msDS-ReplAttributeMetaData or msDS-ReplValueMetaData values into objects.

    .DESCRIPTION
    Each value is an XML fragment (DS_REPL_ATTR_META_DATA or DS_REPL_VALUE_META_DATA, MS-ADTS 3.1.1.4.5).
    Every child element becomes a property with its element name. ftime* elements become UTC dates, with
    the zero date 1601-01-01 returned as $null; dw*, usn* and cb* elements become numbers. Values that
    are not valid XML are skipped.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Value
    )

    process {
        foreach ($fragment in $Value) {
            if (-not $fragment) { continue }
            $clean = $fragment.TrimEnd([char]0).Trim()
            try {
                $xml = [xml]$clean
            } catch {
                Write-Verbose "Skipping replication metadata that is not XML: $_"
                continue
            }
            $record = [ordered]@{}
            foreach ($node in $xml.DocumentElement.ChildNodes) {
                if ($node.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
                $name = $node.LocalName
                $text = $node.InnerText
                $record[$name] = if ($name -like 'ftime*') {
                    $date = [datetime]::MinValue
                    if ([datetime]::TryParse($text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal', [ref]$date) -and $date.Year -gt 1601) { $date } else { $null }
                } elseif ($name -match '^(dw|usn|cb)') {
                    $number = 0L
                    if ([long]::TryParse($text, [ref]$number)) { $number } else { $text }
                } else {
                    $text
                }
            }
            [pscustomobject]$record
        }
    }
}

function ConvertTo-AdsecDnsName {
    <#
    .SYNOPSIS
    Turns a naming context such as DC=contoso,DC=com into its DNS name, contoso.com.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $DistinguishedName
    )

    (@($DistinguishedName -split ',' | Where-Object { $_ -match '^\s*DC=' } | ForEach-Object { ($_ -split '=', 2)[1].Trim() }) -join '.')
}
