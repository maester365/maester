function Invoke-MtLdapSearch {
    <#
    .SYNOPSIS
    Searches LDAP, optionally consuming converted responses one page at a time.
    .PARAMETER Timeout
    Optional positive timeout per LDAP request, in whole seconds. If omitted, uses the connection's timeout.
    .PARAMETER ProcessPage
    Optional page consumer. When supplied, receives a page envelope and PageState for each response;
    the search returns no entries and discards any output from the callback.
    .PARAMETER PageState
    Caller-owned state passed unchanged as the second argument to ProcessPage.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [System.DirectoryServices.Protocols.LdapConnection] $Connection,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $SearchBase,

        [ValidateSet('Base', 'OneLevel', 'Subtree')]
        [string] $Scope = 'Subtree',

        [string] $Filter = '(objectClass=*)',

        [string[]] $Attributes = @(),

        [int] $PageSize = 1000,

        [switch] $ReturnDirectoryEntry,

        [System.DirectoryServices.SecurityMasks] $SecurityDescriptorFlags,

        [timespan] $Timeout,

        [scriptblock] $ProcessPage,

        [object] $PageState,

        # Opt-in contract for the modular query API. Legacy conversion remains the default.
        [switch] $AsAttributeBag,

        [switch] $RequireComplete
    )

    function ConvertTo-LdapFilterLiteral {
        param(
            [AllowNull()]
            [string] $Value
        )

        if ($null -eq $Value) {
            return $null
        }

        $builder = New-Object -TypeName System.Text.StringBuilder
        foreach ($character in $Value.ToCharArray()) {
            switch ($character) {
                '(' { [void]$builder.Append('\28') }
                ')' { [void]$builder.Append('\29') }
                '*' { [void]$builder.Append('\2a') }
                '\' { [void]$builder.Append('\5c') }
                ([char]0) { [void]$builder.Append('\00') }
                default { [void]$builder.Append($character) }
            }
        }

        return $builder.ToString()
    }

    function Convert-SearchEntry {
        param($Entry)

        if ($AsAttributeBag) {
            return ConvertFrom-MtADQueryEntry -Entry $Entry -Attributes $Attributes
        }

        $properties = [ordered]@{
            DistinguishedName = [string]$Entry.DistinguishedName
        }

        if ($null -ne $Entry.Attributes) {
            $attributeNames = if ($Entry.Attributes -is [System.Collections.IDictionary]) {
                @($Entry.Attributes.Keys)
            }
            else {
                @($Entry.Attributes.AttributeNames)
            }

            foreach ($attributeName in $attributeNames) {
                $rawAttribute = if ($Entry.Attributes -is [System.Collections.IDictionary]) {
                    $Entry.Attributes[$attributeName]
                }
                else {
                    $Entry.Attributes[[string]$attributeName]
                }

                $convertedValues = [System.Collections.Generic.List[object]]::new()
                if ($rawAttribute -is [byte[]]) {
                    $convertedValues.Add((ConvertFrom-MtLdapValue -Value $rawAttribute -AttributeName ([string]$attributeName))) | Out-Null
                }
                else {
                    foreach ($rawValue in @($rawAttribute)) {
                        $convertedValues.Add((ConvertFrom-MtLdapValue -Value $rawValue -AttributeName ([string]$attributeName))) | Out-Null
                    }
                }

                $properties[[string]$attributeName] = if ($convertedValues.Count -le 1) {
                    if ($convertedValues.Count -eq 0) { $null } else { $convertedValues[0] }
                }
                else {
                    @($convertedValues)
                }
            }
        }


        if ($null -ne $requestedAttributes) {
            foreach ($requestedAttr in $requestedAttributes) {
                if ($requestedAttr -eq '*' -or $requestedAttr -eq '+' -or $requestedAttr -eq '1.1') {
                    continue
                }

                if ($requestedAttr -ieq 'distinguishedName') {
                    continue
                }

                $existingKey = $null
                foreach ($key in $properties.Keys) {
                    if ($key -ieq $requestedAttr) {
                        $existingKey = $key
                        break
                    }
                }

                if ($null -ne $existingKey) {
                    continue
                }

                if ($requestedAttr -imatch '^([^;]+);range=\d+-\*$') {
                    $baseName = $matches[1]
                    $hasRangedResponse = $false
                    foreach ($key in $properties.Keys) {
                        if ($key -imatch ('^' + [regex]::Escape($baseName) + ';range=\d+-(?:\d+|\*)$')) {
                            $hasRangedResponse = $true
                            break
                        }
                    }

                    if ($hasRangedResponse) {
                        continue
                    }
                }

                $properties[$requestedAttr] = $null
            }
        }

        if ($ReturnDirectoryEntry.IsPresent) {
            $properties['DirectoryEntry'] = $Entry
        }

        return [PSCustomObject]$properties
    }

    function Get-PageControlFromResponse {
        param($Response)

        foreach ($control in @($Response.Controls)) {
            if ($control -is [System.DirectoryServices.Protocols.PageResultResponseControl]) {
                return $control
            }

            if ($null -ne $control -and $control.PSObject.Properties['Cookie']) {
                return $control
            }
        }

        return $null
    }

    if (($AsAttributeBag -or $RequireComplete) -and ($ReturnDirectoryEntry -or $null -ne $ProcessPage)) {
        throw 'The modular query contract cannot be combined with DirectoryEntry output or page callbacks.'
    }
    if ($AsAttributeBag -and (-not $Attributes -or $Attributes.Count -eq 0)) {
        throw 'Attribute-bag conversion requires explicit Attributes.'
    }
    $results = [System.Collections.Generic.List[object]]::new()
    $requestedAttributes = [string[]]$Attributes
    if ($null -eq $requestedAttributes -or $requestedAttributes.Count -eq 0) {
        $requestedAttributes = $null
    }
    $searchScope = [System.DirectoryServices.Protocols.SearchScope]::$Scope
    $effectiveTimeout = if ($PSBoundParameters.ContainsKey('Timeout')) { $Timeout } else { $null }
    # LDAP encodes the search request's time limit as an integer number of seconds.
    if ($null -ne $effectiveTimeout -and
        ($effectiveTimeout -le [timespan]::Zero -or $effectiveTimeout.Ticks % [timespan]::TicksPerSecond -ne 0)) {
        throw 'LDAP search Timeout must be a positive duration in whole seconds.'
    }
    $pageCookie = [byte[]]@()
    $pageNumber = 0
    [long]$objectsRead = 0

    do {
        $request = New-Object -TypeName System.DirectoryServices.Protocols.SearchRequest -ArgumentList @(
            $SearchBase,
            $Filter,
            $searchScope,
            $requestedAttributes
        )

        if ($null -ne $effectiveTimeout) {
            $request.TimeLimit = $effectiveTimeout
        }

        $pageControl = $null
        if ($PageSize -gt 0) {
            $pageControl = New-Object -TypeName System.DirectoryServices.Protocols.PageResultRequestControl -ArgumentList $PageSize
            $pageControl.Cookie = $pageCookie
            [void]$request.Controls.Add($pageControl)
        }

        if ($PSBoundParameters.ContainsKey('SecurityDescriptorFlags')) {
            $securityDescriptorControl = New-Object -TypeName System.DirectoryServices.Protocols.SecurityDescriptorFlagControl -ArgumentList $SecurityDescriptorFlags
            [void]$request.Controls.Add($securityDescriptorControl)
        }

        if ($RequireComplete) {
            # Bound this query to one naming context instead of silently chasing other partitions.
            [void]$request.Controls.Add([System.DirectoryServices.Protocols.DomainScopeControl]::new())
        }

        try {
            $overrideProperty = $Connection.PSObject.Properties['MtSendRequestOverride']
            if ($null -ne $overrideProperty) {
                $response = & $overrideProperty.Value $request $effectiveTimeout
            }
            elseif ($null -ne $effectiveTimeout) {
                $response = $Connection.SendRequest($request, $effectiveTimeout)
            }
            else {
                $response = $Connection.SendRequest($request)
            }
        }
        catch [System.DirectoryServices.Protocols.DirectoryOperationException] {
            throw  # Preserve the typed exception so callers can inspect ResultCode
        }
        catch [System.OperationCanceledException] {
            throw 'LDAP search was cancelled.'
        }
        catch [System.TimeoutException] {
            $timeoutText = if ($null -ne $effectiveTimeout) { $effectiveTimeout.ToString() } else { $Connection.Timeout.ToString() }
            throw "LDAP search timed out after $timeoutText."
        }
        catch {
            throw "LDAP search failed. $($_.Exception.Message)"
        }

        if ($RequireComplete -and ($null -eq $response.ResultCode -or
            $response.ResultCode -ne [System.DirectoryServices.Protocols.ResultCode]::Success)) {
            throw 'LDAP did not return a successful, complete query response.'
        }
        if ($RequireComplete -and @($response.References).Where({ $null -ne $_ }).Count -gt 0) {
            throw 'LDAP returned continuation references despite domain-scoped collection.'
        }

        if ($null -ne $ProcessPage) {
            $pageEntries = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @($response.Entries)) {
                $pageEntries.Add((Convert-SearchEntry -Entry $entry)) | Out-Null
            }
        }
        else {
            foreach ($entry in @($response.Entries)) {
                $results.Add((Convert-SearchEntry -Entry $entry)) | Out-Null
            }
        }

        $pageResponseControl = Get-PageControlFromResponse -Response $response
        if ($RequireComplete -and $PageSize -gt 0 -and $null -eq $pageResponseControl) {
            throw 'LDAP did not return the required paging response control.'
        }
        $pageCookie = if ($null -ne $pageResponseControl -and $null -ne $pageResponseControl.Cookie) {
            [byte[]]@($pageResponseControl.Cookie)
        }
        else {
            [byte[]]@()
        }

        if ($null -ne $ProcessPage) {
            $pageNumber++
            $objectsRead += [long]$pageEntries.Count
            [long]$estimatedTotal = 0
            if ($PageSize -gt 0 -and $null -ne $pageResponseControl -and
                $pageResponseControl.PSObject.Properties['TotalCount'] -and $pageResponseControl.TotalCount -gt 0) {
                $estimatedTotal = [long]$pageResponseControl.TotalCount
            }
            $page = [pscustomobject]@{
                Entries = [object[]]$pageEntries.ToArray()
                PageNumber = [int]$pageNumber
                ObjectsRead = [long]$objectsRead
                EstimatedTotal = [long]$estimatedTotal
                HasMore = [bool]($PageSize -gt 0 -and $pageCookie.Length -gt 0)
            }
            $null = & $ProcessPage $page $PageState
        }
    }
    while ($PageSize -gt 0 -and $pageCookie.Length -gt 0)

    if ($null -eq $ProcessPage) {
        return @($results)
    }
}
