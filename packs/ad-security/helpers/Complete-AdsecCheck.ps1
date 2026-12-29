function Complete-AdsecCheck {
    <#
    .SYNOPSIS
    Finishes a check from the objects it found: drops excluded objects, writes the result table, and
    returns $true (pass) when nothing is left, else $false.

    .DESCRIPTION
    Each row is a display object. A property named _Ids (a list of distinguished names, SIDs or names)
    is matched against the ADSEC.Exclusions setting for the test and is not shown; every other property
    is a column, in order. FailSummary may contain {0}, replaced with the number of objects found.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $TestId,

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Rows = @(),

        [Parameter(Mandatory)]
        [string] $PassSummary,

        [Parameter(Mandatory)]
        [string] $FailSummary,

        # Extra markdown shown after the summary, pass or fail.
        [string] $Note,

        # Keep the rows in the order given, instead of sorting them by the first column.
        [switch] $NoSort
    )

    $exclusions = Get-AdsecExclusion -TestId $TestId
    $kept = @(foreach ($row in @($Rows | Where-Object { $null -ne $_ })) {
            $ids = if ($row.PSObject.Properties['_Ids']) { @($row._Ids | ForEach-Object { [string]$_ }) } else { @() }
            if ($ids.Count -gt 0 -and (Test-AdsecExcluded -Exclusion $exclusions -Identifier $ids)) { continue }
            $row
        })

    $passed = $kept.Count -eq 0
    $summary = if ($passed) { $PassSummary } else { $FailSummary -f $kept.Count }
    if ($Note) { $summary += "`n`n$Note" }
    $columns = if ($kept.Count -gt 0) { @($kept[0].PSObject.Properties.Name | Where-Object { $_ -ne '_Ids' }) } else { @() }
    if ($columns.Count -gt 0 -and -not $NoSort) { $sortColumn = $columns[0]; $kept = @($kept | Sort-Object -Property @{ Expression = { $_.$sortColumn } }) }
    Add-MtTestResultDetail -Result (Format-AdsecResult -Summary $summary -Rows $kept -Columns $columns)
    return $passed
}

function Complete-AdsecInvestigate {
    <#
    .SYNOPSIS
    Reports that a check could not decide (the data it needs could not be read) and returns $null, so the
    result is Investigate. Use it as: return (Complete-AdsecInvestigate -Reason '...').
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Reason
    )

    Add-MtTestResultDetail -Investigate -Result $Reason
    return $null
}

function Complete-AdsecNotConnected {
    <#
    .SYNOPSIS
    Reports that the pack has no Active Directory connection and returns $null (Skipped).
    #>
    [CmdletBinding()]
    param()

    Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Active Directory data could not be read.'
    return $null
}

function Get-AdsecSettingNumber {
    <#
    .SYNOPSIS
    Reads a numeric pack setting, falling back to the default when it is missing or not a number.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [string] $Name,

        [Parameter(Mandatory)]
        [int] $Default
    )

    $value = Get-MtSetting -Name $Name -Default $Default
    $number = 0
    if ([int]::TryParse([string]$value, [ref]$number) -and $number -gt 0) { return $number }
    return $Default
}

function Get-AdsecAgeDays {
    <#
    .SYNOPSIS
    Returns the whole days since a UTC date, or $null when there is no date.
    #>
    [CmdletBinding()]
    [OutputType([Nullable[int]])]
    param(
        [AllowNull()]
        [Nullable[datetime]] $Date
    )

    if ($null -eq $Date) { return $null }
    return [int][math]::Floor(([datetime]::UtcNow - $Date.ToUniversalTime()).TotalDays)
}

function Format-AdsecDate {
    <#
    .SYNOPSIS
    Formats a date for a result table as yyyy-MM-dd, or a given word ('Never' by default) when empty.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [Nullable[datetime]] $Date,

        [string] $Empty = 'Never'
    )

    if ($null -eq $Date) { return $Empty }
    return $Date.ToString('yyyy-MM-dd')
}

function Get-AdsecDomainObject {
    <#
    .SYNOPSIS
    Returns the domain root object's policy attributes and the forest functional level, read once per
    connection.

    .DESCRIPTION
    Properties: FunctionalLevel (domain msDS-Behavior-Version), ForestFunctionalLevel, MachineAccountQuota,
    MinPasswordLength, PasswordHistoryLength, ExpirePasswordsOnSmartCardOnly ($null when not set) and the
    raw entry as Entry.
    #>
    [CmdletBinding()]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('DomainObject')) { return $cache['DomainObject'] }
    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }

    $domain = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Scope Base -Filter '(objectClass=*)' -Attributes @(
        'msDS-Behavior-Version', 'ms-DS-MachineAccountQuota', 'minPwdLength', 'pwdHistoryLength',
        'msDS-ExpirePasswordsOnSmartCardOnlyAccounts') | Select-Object -First 1
    $partitions = Invoke-AdsecLdapSearch -BaseDN "CN=Partitions,$($context.ConfigurationNamingContext)" -Scope Base -Filter '(objectClass=*)' -Attributes 'msDS-Behavior-Version' | Select-Object -First 1
    if ($null -eq $domain) { return $null }

    $result = [pscustomobject]@{
        FunctionalLevel                = if ($null -ne $domain.'msDS-Behavior-Version') { [int]$domain.'msDS-Behavior-Version' } else { $null }
        ForestFunctionalLevel          = if ($partitions -and $null -ne $partitions.'msDS-Behavior-Version') { [int]$partitions.'msDS-Behavior-Version' } else { $null }
        MachineAccountQuota            = if ($null -ne $domain.'ms-DS-MachineAccountQuota') { [int]$domain.'ms-DS-MachineAccountQuota' } else { $null }
        MinPasswordLength              = if ($null -ne $domain.minPwdLength) { [int]$domain.minPwdLength } else { $null }
        PasswordHistoryLength          = if ($null -ne $domain.pwdHistoryLength) { [int]$domain.pwdHistoryLength } else { $null }
        ExpirePasswordsOnSmartCardOnly = if ($null -ne $domain.'msDS-ExpirePasswordsOnSmartCardOnlyAccounts') { [string]$domain.'msDS-ExpirePasswordsOnSmartCardOnlyAccounts' -eq 'TRUE' } else { $null }
        Entry                          = $domain
    }
    $cache['DomainObject'] = $result
    return $result
}

function ConvertFrom-AdsecFunctionalLevel {
    <#
    .SYNOPSIS
    Names an msDS-Behavior-Version value (MS-ADTS 6.1.4.2 and 7.1.4.2).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [Nullable[int]] $Value
    )

    switch ($Value) {
        0 { 'Windows 2000' }
        1 { 'Windows Server 2003 interim' }
        2 { 'Windows Server 2003' }
        3 { 'Windows Server 2008' }
        4 { 'Windows Server 2008 R2' }
        5 { 'Windows Server 2012' }
        6 { 'Windows Server 2012 R2' }
        7 { 'Windows Server 2016' }
        10 { 'Windows Server 2025' }
        $null { 'Unknown' }
        default { "Level $Value" }
    }
}

function Get-AdsecDsHeuristic {
    <#
    .SYNOPSIS
    Returns the forest's dSHeuristics string (CN=Directory Service,CN=Windows NT,CN=Services in the
    configuration partition), '' when it is not set, or $null when it cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $cache = Get-AdsecSessionCache
    if ($cache.ContainsKey('DsHeuristics')) { return $cache['DsHeuristics'] }
    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return $null }
    $entry = Invoke-AdsecLdapSearch -BaseDN "CN=Directory Service,CN=Windows NT,CN=Services,$($context.ConfigurationNamingContext)" -Scope Base `
        -Filter '(objectClass=*)' -Attributes 'dSHeuristics' | Select-Object -First 1
    if ($null -eq $entry) { return $null }
    $value = if ($entry.dSHeuristics) { [string]$entry.dSHeuristics } else { '' }
    $cache['DsHeuristics'] = $value
    return $value
}

function Get-AdsecDsHeuristicChar {
    <#
    .SYNOPSIS
    Returns the character at a 1-based position of a dSHeuristics string, or '' when the string is shorter.
    Positions are defined in MS-ADTS 6.1.1.2.4.1.2.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Value,

        [Parameter(Mandatory)]
        [int] $Position
    )

    if (-not $Value -or $Value.Length -lt $Position) { return '' }
    return [string]$Value[$Position - 1]
}

function Get-AdsecObjectBySid {
    <#
    .SYNOPSIS
    Reads objects of the connected domain by SID, in batches, and returns their entries with the
    attributes asked for (objectSid is always included).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Sid = @(),

        [string[]] $Attributes = @()
    )

    $context = Get-AdsecLdapContext
    if ($null -eq $context -or $Sid.Count -eq 0) { return }
    $attributeList = @($Attributes + 'objectSid' | Select-Object -Unique)
    $unique = @($Sid | Where-Object { $_ -match '^S-1-5-21-' } | Select-Object -Unique)
    for ($i = 0; $i -lt $unique.Count; $i += 50) {
        $batch = $unique[$i..([math]::Min($i + 49, $unique.Count - 1))]
        $filter = '(|' + (($batch | ForEach-Object { "(objectSid=$_)" }) -join '') + ')'
        Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes $attributeList
    }
}

function Get-AdsecTier0Account {
    <#
    .SYNOPSIS
    Returns the Tier 0 user and computer accounts of the connected domain (members of the privileged
    groups, and the built-in Administrator and krbtgt) with the attributes asked for, plus Via (the
    privileged groups each is in) and Sid.
    #>
    [CmdletBinding()]
    param(
        [string[]] $Attributes = @()
    )

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return }
    $context = Get-AdsecLdapContext
    $via = @{}
    foreach ($member in $privileged.Members) {
        if ($member.ObjectClass -in 'user', 'computer', 'msDS-GroupManagedServiceAccount', 'msDS-ManagedServiceAccount', 'inetOrgPerson') {
            $via[$member.Sid] = @($member.Via)
        }
    }
    foreach ($rid in 500, 502) {
        if ($context.DomainSid) {
            $key = "$($context.DomainSid.Value)-$rid"
            if (-not $via.ContainsKey($key)) { $via[$key] = @(if ($rid -eq 500) { 'Built-in Administrator' } else { 'krbtgt' }) }
        }
    }
    $wanted = @($Attributes + 'sAMAccountName', 'userAccountControl', 'objectClass' | Select-Object -Unique)
    foreach ($entry in Get-AdsecObjectBySid -Sid @($via.Keys) -Attributes $wanted) {
        $sid = (ConvertTo-AdsecSid -Value $entry.objectSid).Value
        $entry | Add-Member -NotePropertyName Sid -NotePropertyValue $sid -Force
        $entry | Add-Member -NotePropertyName Via -NotePropertyValue (@($via[$sid]) -join ', ') -Force
        $entry
    }
}
