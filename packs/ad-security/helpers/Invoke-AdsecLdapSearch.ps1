function Invoke-AdsecLdapSearch {
    <#
    .SYNOPSIS
    Runs a paged LDAP search on the pack's connection and returns one object per entry.

    .DESCRIPTION
    Each result has DistinguishedName plus one property per requested attribute, named as requested.
    Single values come back as one value and multiple values as an array. Binary attributes (objectSid,
    objectGUID, nTSecurityDescriptor and others ending in a binary syntax) come back as byte arrays, and
    everything else as strings. An attribute the entry lacks is $null.

    With -SecurityDescriptor, the search asks for the owner and DACL (not the SACL, which needs extra
    rights), so nTSecurityDescriptor can be read by an ordinary user.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $BaseDN,

        [Parameter(Mandatory)]
        [string] $Filter,

        [string[]] $Attributes = @(),

        [ValidateSet('Base', 'OneLevel', 'Subtree')]
        [string] $Scope = 'Subtree',

        # Ask for the owner and DACL in nTSecurityDescriptor.
        [switch] $SecurityDescriptor,

        # Also return deleted objects (LDAP_SERVER_SHOW_DELETED_OID), for example in CN=Deleted Objects.
        [switch] $IncludeDeleted,

        [int] $PageSize = 500
    )

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { throw 'The pack is not connected to Active Directory: Connect-Maester -Service ActiveDirectory, ADSEC.Ldap.' }

    $binaryAttributes = @(
        'objectsid', 'objectguid', 'ntsecuritydescriptor', 'sidhistory', 'msds-allowedtoactonbehalfofotheridentity',
        'msds-groupmsamembership', 'securityidentifier', 'schemaidguid', 'attributesecurityguid', 'cacertificate',
        'usercertificate', 'msds-keycredentiallink', 'pkiexpirationperiod', 'pkioverlapperiod', 'logonhours',
        'ldapipdenylist', 'ms-ds-consistencyguid'
    )

    $request = [System.DirectoryServices.Protocols.SearchRequest]::new(
        $BaseDN, $Filter, [System.DirectoryServices.Protocols.SearchScope]::$Scope, [string[]]$Attributes)
    $pageControl = [System.DirectoryServices.Protocols.PageResultRequestControl]::new($PageSize)
    [void]$request.Controls.Add($pageControl)
    if ($IncludeDeleted) { [void]$request.Controls.Add([System.DirectoryServices.Protocols.ShowDeletedControl]::new()) }
    if ($SecurityDescriptor) {
        $sdFlags = [System.DirectoryServices.Protocols.SecurityMasks]::Owner -bor [System.DirectoryServices.Protocols.SecurityMasks]::Dacl
        [void]$request.Controls.Add([System.DirectoryServices.Protocols.SecurityDescriptorFlagControl]::new($sdFlags))
    }

    do {
        $response = [System.DirectoryServices.Protocols.SearchResponse]$context.Connection.SendRequest($request)
        foreach ($entry in $response.Entries) {
            $item = [ordered]@{ DistinguishedName = $entry.DistinguishedName }
            foreach ($name in $Attributes) {
                $attribute = $entry.Attributes[$name]
                $type = if ($binaryAttributes -contains $name.ToLowerInvariant()) { [byte[]] } else { [string] }
                $rangedName = if ($null -eq $attribute) { @($entry.Attributes.AttributeNames) | Where-Object { $_ -like "$name;range=*" } | Select-Object -First 1 }
                if ($rangedName) {
                    # More values than the server returns at once (MaxValRange): read the rest range by range.
                    $values = @(Get-AdsecRangedValue -Connection $context.Connection -DistinguishedName $entry.DistinguishedName -Name $name -First $entry.Attributes[$rangedName] -FirstName $rangedName -Type $type)
                    if ($values.Count -eq 0) { $item[$name] = $null; continue }
                    $item[$name] = if ($values.Count -eq 1) { , $values[0] } else { $values }
                    continue
                }
                if ($null -eq $attribute -or $attribute.Count -eq 0) { $item[$name] = $null; continue }
                $values = $attribute.GetValues($type)
                $item[$name] = if ($values.Count -eq 1) { , $values[0] } else { $values }
            }
            [pscustomobject]$item
        }

        $pageResponse = $response.Controls | Where-Object { $_ -is [System.DirectoryServices.Protocols.PageResultResponseControl] } | Select-Object -First 1
        $cookie = if ($pageResponse) { $pageResponse.Cookie } else { $null }
        $pageControl.Cookie = $cookie
    } while ($cookie -and $cookie.Length -gt 0)
}


function Get-AdsecRangedValue {
    <#
    .SYNOPSIS
    Returns every value of an attribute the server returned in ranges ("member;range=0-1499"), reading
    the following ranges with base searches until the last one ("member;range=1500-*").
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Connection,

        [Parameter(Mandatory)]
        [string] $DistinguishedName,

        [Parameter(Mandatory)]
        [string] $Name,

        [Parameter(Mandatory)]
        [System.DirectoryServices.Protocols.DirectoryAttribute] $First,

        [Parameter(Mandatory)]
        [string] $FirstName,

        [Parameter(Mandatory)]
        [type] $Type
    )

    $all = [System.Collections.Generic.List[object]]::new()
    $current = $First
    $currentName = $FirstName
    for ($round = 0; $round -lt 10000; $round++) {
        foreach ($value in $current.GetValues($Type)) { $all.Add($value) }
        if ($currentName -notmatch ';range=(\d+)-(\d+|\*)$' -or $Matches[2] -eq '*') { break }
        $next = [long]$Matches[2] + 1
        $request = [System.DirectoryServices.Protocols.SearchRequest]::new(
            $DistinguishedName, '(objectClass=*)', [System.DirectoryServices.Protocols.SearchScope]::Base, [string[]]@("$Name;range=$next-*"))
        $response = [System.DirectoryServices.Protocols.SearchResponse]$Connection.SendRequest($request)
        $entry = $response.Entries | Select-Object -First 1
        if ($null -eq $entry) { break }
        $currentName = @($entry.Attributes.AttributeNames) | Where-Object { $_ -like "$Name;range=*" } | Select-Object -First 1
        if (-not $currentName) { break }
        $current = $entry.Attributes[$currentName]
    }
    # Unrolled on purpose: the caller collects the values with @().
    $all
}
