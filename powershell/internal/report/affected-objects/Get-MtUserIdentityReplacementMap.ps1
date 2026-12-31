function Get-MtUserIdentityReplacementMap {
    <#
    .SYNOPSIS
    Builds the map of user identity values (display name, UPN, object id) to redact from generated reports.

    .DESCRIPTION
    Uses the affected objects attached to the Maester results to find every user object and maps
    that user's display name (or UPN) and object id to the object's stable UniqueId, so reports
    remain correlatable across runs. The token is a pseudonym, not anonymization: see Get-MtAffectedObjectUniqueId.

    Handles both single-tenant results and merged multi-tenant results (Tenants property).

    Redaction is best effort: only users that were captured in the affected objects can be
    redacted. Text that names a user without the run referencing that object is not detected.

    A display name that is also an ordinary word of the report itself (a user called "Admin" while a
    test title says "global admin") is left out of the map, because replacing it would rewrite the
    report's own text, not only the places that name the user. The user's object id and UPN are
    still redacted. A word counts as the report's own when it occurs, as a whole word, in the title,
    name or description of a test that did not report that user.

    With -IncludeSessionCache the users in the cached Graph responses of the current session are
    added too: every object that carries both an id and a userPrincipalName, at any depth. This
    covers users that a check only read as part of a list, such as the member users that MT.1033
    puts in its test titles, and users inside another object, such as the principal of a role
    assignment. Only their UPN and id are mapped, not their display name.

    -IncludeSessionCache also adds the Active Directory users that the checks read and the results
    name: their SID, SAM account name and name. The built-in accounts, such as Administrator,
    are the same in every domain and are left as they are.

    The signed-in account (Account and MgContext.Account) is always mapped, because every report
    carries it whether or not the run read that user from Graph. When the account was also read
    from Graph, the token of its object id is reused.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The Maester results object to scan for user objects.
        [Parameter(Mandatory = $true)]
        [psobject] $MaesterResults,

        # Also map users found in the Graph responses cached by the current session.
        [Parameter(Mandatory = $false)]
        [switch] $IncludeSessionCache
    )

    $tenants = if ($MaesterResults.PSObject.Properties.Name -contains 'Tenants') {
        @($MaesterResults.Tenants)
    } else {
        @($MaesterResults)
    }

    $replacements = @{}
    # Display name -> ids of the tests that reported a user with that name.
    $displayNames = @{}
    $addUserObject = {
        param($affectedObject, [switch] $KeepExisting)
        $uniqueId = $affectedObject.UniqueId
        if ([string]::IsNullOrWhiteSpace($uniqueId) -and $affectedObject.Id) {
            $uniqueId = Get-MtAffectedObjectUniqueId -System $affectedObject.System -Type $affectedObject.Type -Id $affectedObject.Id
        }
        if ([string]::IsNullOrWhiteSpace($uniqueId)) { return }

        $values = @()
        # Very short display names would match unrelated substrings across the whole
        # report (a user called "Ed" would corrupt every word containing "ed"), so only
        # values long enough to be specific are redacted by substring replacement.
        if ($affectedObject.DisplayName -and ([string]$affectedObject.DisplayName).Length -ge 4) {
            $displayName = [string]$affectedObject.DisplayName
            $values += $displayName
            # A UPN or id can stand in for a missing name. It always stays in the map.
            if (-not $displayName.Contains('@') -and -not ($displayName -as [guid])) {
                $displayNames[$displayName] += @($affectedObject.Tests | Where-Object { $_ })
            }
        }
        if ($affectedObject.Id) { $values += [string]$affectedObject.Id }
        $userPrincipalName = Get-ObjectProperty $affectedObject 'UserPrincipalName'
        if ($userPrincipalName) { $values += [string]$userPrincipalName }
        foreach ($value in $values) {
            if ($KeepExisting -and $replacements.ContainsKey($value)) { continue }
            $replacements[$value] = $uniqueId
        }
    }

    # A user the cache only saw by UPN (users/{upn}) has a UPN-derived token. Map those last so the
    # object id token wins and one user does not get two tokens depending on inventory order.
    $upnKeyedUsers = [System.Collections.Generic.List[object]]::new()
    foreach ($tenant in $tenants) {
        foreach ($affectedObject in @($tenant.AffectedObjects | Where-Object { $_.Type -eq 'User' })) {
            if (([string]$affectedObject.Id).Contains('@')) {
                $upnKeyedUsers.Add($affectedObject)
            } else {
                & $addUserObject $affectedObject
            }
        }
    }

    if ($IncludeSessionCache -and $__MtSession.GraphCache) {
        foreach ($response in @($__MtSession.GraphCache.Values)) {
            if ($null -eq $response -or $response -is [string]) { continue }
            # A user can be inside another object (the principal of a role assignment, the members of an
            # expanded group), so every object in the response is looked at. No recursion: a list can hold
            # every user of a large tenant.
            $pending = [System.Collections.Generic.Stack[object]]::new()
            $pending.Push($response)
            while ($pending.Count -gt 0) {
                $item = $pending.Pop()
                if ($item -is [System.Collections.IDictionary]) {
                    $values = $item.Values
                } elseif ($item -is [System.Collections.IEnumerable]) {
                    foreach ($element in $item) {
                        if ($null -ne $element -and $element -isnot [string] -and $element -isnot [ValueType]) { $pending.Push($element) }
                    }
                    continue
                } elseif ($item -is [System.Management.Automation.PSCustomObject]) {
                    $values = $item.PSObject.Properties.Value
                } else {
                    continue
                }
                foreach ($value in $values) {
                    if ($null -ne $value -and $value -isnot [string] -and $value -isnot [ValueType]) { $pending.Push($value) }
                }

                $userPrincipalName = [string]$item.userPrincipalName
                $id = [string]$item.id
                if (-not $userPrincipalName -or -not $id) { continue }

                # Same identity as the cache-derived inventory record, so both yield the same token.
                $uniqueId = Get-MtAffectedObjectUniqueId -System 'EntraID' -Type 'User' -Id $id
                # Display names are skipped: a large list read brings in generic names such as "Support".
                if (-not $replacements.ContainsKey($userPrincipalName)) { $replacements[$userPrincipalName] = $uniqueId }
                if (-not $replacements.ContainsKey($id)) { $replacements[$id] = $uniqueId }
            }
        }
    }

    foreach ($affectedObject in $upnKeyedUsers) {
        & $addUserObject $affectedObject -KeepExisting
    }

    if ($IncludeSessionCache -and $__MtSession.ADCache) {
        $adUsers = @(foreach ($key in @($__MtSession.ADCache.Keys)) {
                if ($key -like 'DomainState:Users*') { $__MtSession.ADCache[$key]['Users'] }
            }) | Where-Object { $_ }
        if ($adUsers) {
            # Names are searched for one by one in every output, which is slow for every user of a large
            # domain, so only the users that the results name are added.
            $resultText = [string](ConvertTo-Json -InputObject @($tenants.Tests) -Depth 5 -WarningAction SilentlyContinue)
            # A result can hold a name with markdown escapes (jane\_doe), and json adds its own (\n, \\). Both start with a
            # backslash, so the escapes are taken out and an underscore splits words here and below.
            $resultText = [regex]::Replace($resultText, '\\(?:u[0-9a-fA-F]{4}|.)', ' ')
            $resultWords = [System.Collections.Generic.HashSet[string]]::new([string[]][regex]::Split($resultText, '[\W_]+'), [System.StringComparer]::OrdinalIgnoreCase)
            # Values such as the result, the severity and the product must stay as they are: replacing them would change
            # what the report counts. An account with such a name ('failed') is left out.
            $fieldValues = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($test in @($tenants.Tests)) {
                if ($null -eq $test) { continue }
                foreach ($field in $test.PSObject.Properties) {
                    if ($field.Name -in 'Title', 'Name', 'ReasonDetail') { continue }
                    foreach ($fieldValue in @($field.Value)) { if ($fieldValue -is [string]) { $null = $fieldValues.Add($fieldValue) } }
                }
            }
            foreach ($user in $adUsers) {
                $sid = [string]$user.SID
                # Relative ids under 1000 are the built-in accounts.
                if ($sid -match '-(\d+)$' -and [long]$Matches[1] -lt 1000) { continue }
                $id = if ($sid) { $sid } else { [string]$user.DistinguishedName }
                if (-not $id) { continue }
                $uniqueId = $null
                foreach ($property in 'SID', 'SamAccountName', 'Name') {
                    $value = [string]$user.$property
                    # Short names match unrelated text, as for the display names above.
                    if ($value.Length -lt 4 -or $replacements.ContainsKey($value) -or $fieldValues.Contains($value)) { continue }
                    if (@([regex]::Split($value, '[\W_]+') | Where-Object { $_ -and -not $resultWords.Contains($_) }).Count -gt 0) { continue }
                    if (-not $uniqueId) { $uniqueId = Get-MtAffectedObjectUniqueId -System 'ActiveDirectory' -Type 'User' -Id $id }
                    $replacements[$value] = $uniqueId
                    if ($property -in 'SamAccountName', 'Name') { $displayNames[$value] += @() }
                }
            }
        }
    }

    # A display name that is also an ordinary word of the report cannot be told apart from it once the
    # report is a string, so it is not redacted. Tests that reported the user do not count: a check that
    # runs once per user can have the user's name in its title.
    $testTexts = @(foreach ($test in @($tenants.Tests)) {
            if ($null -eq $test) { continue }
            [PSCustomObject]@{ Id = $test.Id; Text = @($test.Title, $test.Name, $test.ResultDetail.TestDescription) -join "`n" }
        })
    $words = [System.Collections.Generic.HashSet[string]]::new([string[]][regex]::Split(($testTexts.Text -join "`n"), '\W+'), [System.StringComparer]::OrdinalIgnoreCase)
    foreach ($displayName in $displayNames.Keys) {
        # Most names start with a word that no test uses, so only a few are searched for in every test.
        if (-not $words.Contains([regex]::Match($displayName, '\w+').Value)) { continue }
        $wholeWord = "(?<![\w-])$([regex]::Escape($displayName))(?![\w-])"
        foreach ($testText in $testTexts) {
            if ($testText.Text -match $wholeWord -and $displayNames[$displayName] -notcontains $testText.Id) {
                $replacements.Remove($displayName)
                break
            }
        }
    }

    foreach ($tenant in $tenants) {
        foreach ($account in @($tenant.Account, $tenant.MgContext.Account)) {
            $userPrincipalName = [string]$account
            # App-only runs carry no account, and an unconnected run carries a placeholder text.
            if (-not $userPrincipalName.Contains('@') -or $replacements.ContainsKey($userPrincipalName)) { continue }
            $replacements[$userPrincipalName] = Get-MtAffectedObjectUniqueId -System 'EntraID' -Type 'User' -Id $userPrincipalName
        }

        # ConnectionSummary.Details may carry service-specific UPNs (Exchange, Teams, Azure)
        # that differ from the Graph account. Extract any UPN-shaped value and map it, with the
        # same shape ConvertTo-MtRedactedReportContent matches.
        foreach ($entry in @($tenant.ConnectionSummary | Where-Object { $_.Details })) {
            $detail = [string]$entry.Details
            $upnMatches = [regex]::Matches($detail, "(?<![\w-])\w[\w.'+#~!^-]*@[\w-]+(?:\.[\w-]+)*(?![\w-])")
            foreach ($match in $upnMatches) {
                $upn = $match.Value
                if ($replacements.ContainsKey($upn)) { continue }
                $replacements[$upn] = Get-MtAffectedObjectUniqueId -System 'EntraID' -Type 'User' -Id $upn
            }
        }
    }

    return $replacements
}
