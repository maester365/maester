function Test-MtSharedMfaPhoneNumber {
    <#
    .SYNOPSIS
    Checks that no MFA phone number is registered across more than three user accounts.

    .DESCRIPTION
    When the same phone number is registered as a multifactor authentication (MFA) method on many user accounts,
    it often indicates shared MFA tokens or shared accounts, weakening individual accountability and increasing
    the blast radius if that phone or SIM is compromised.

    This check reads `reports/authenticationMethods/userRegistrationDetails` to find users who have a phone
    authentication method registered (`mobilePhone`, `alternateMobilePhone`, or `officePhone`), then uses
    batched Microsoft Graph requests (`GET v1.0/users/{id}/authentication/phoneMethods`) to inspect their
    registered phone numbers. Phone numbers are normalized (ignoring spaces, hyphens, parentheses, and dots)
    and deduplicated per user so a single account registering the same number as both mobile and alternate
    mobile is counted once. Any phone number registered on more than `MaximumAccountsPerPhoneNumber` distinct
    accounts (default `3`) fails the check. If Microsoft Graph returns masked phone numbers (for example when
    running as an Authentication Administrator), the check does not compare them and returns `Investigate`.

    Because reading phone methods requires one batched Graph subrequest per user with phone MFA, this check is
    marked `LongRunning` and does not run by default unless `-IncludeLongRunning` is passed or `MT.1320` is
    selected explicitly.

    .PARAMETER MaximumAccountsPerPhoneNumber
    Maximum number of user accounts allowed to share the same MFA phone number before the number is flagged. Defaults to 3.

    Learn more:
    https://learn.microsoft.com/graph/api/authentication-list-phonemethods

    .EXAMPLE
    Test-MtSharedMfaPhoneNumber

    Returns `$true` when no MFA phone number is shared across more than `MaximumAccountsPerPhoneNumber` user
    accounts, `$false` when one or more numbers exceed that threshold, and `$null` (`NotApplicable` when no
    users have a phone authentication method registered, or `Investigate` when Graph returns masked numbers).

    .LINK
    https://maester.dev/docs/tests/MT.1320
    #>
    [MaesterTest(
        Id = 'MT.1320',
        Title = 'No MFA phone number is shared across more than three user accounts.',
        Product = 'entra',
        Feature = 'authentication-methods',
        Area = 'authentication',
        ResourceType = 'User',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.004',
        Control = 'nist-800-53-r5:IA-5',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        LongRunning,
        Author = 'igcasagra'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Maximum number of user accounts allowed to share the same MFA phone number before the number is flagged.
        [ValidateRange(1, 100)]
        [int] $MaximumAccountsPerPhoneNumber = 3
    )

    $phoneMethodTypes = @('mobilePhone', 'alternateMobilePhone', 'officePhone')

    Write-Verbose 'Reading authentication method registration details to identify users with phone MFA methods.'
    $registrations = @(Invoke-MtGraphRequest -RelativeUri 'reports/authenticationMethods/userRegistrationDetails' `
            -Select 'id', 'userPrincipalName', 'userDisplayName', 'methodsRegistered' `
            -ErrorAction Stop)

    $userById = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $usersWithPhone = [System.Collections.Generic.List[object]]::new()

    foreach ($reg in $registrations) {
        if (-not $reg -or [string]::IsNullOrWhiteSpace([string]$reg.id)) {
            continue
        }
        $methods = @($reg.methodsRegistered)
        $hasPhoneMethod = $false
        foreach ($method in $methods) {
            if ([string]$method -in $phoneMethodTypes) {
                $hasPhoneMethod = $true
                break
            }
        }
        if ($hasPhoneMethod) {
            $id = [string]$reg.id
            if (-not $userById.ContainsKey($id)) {
                $userById[$id] = $reg
                $usersWithPhone.Add($reg)
            }
        }
    }

    if ($usersWithPhone.Count -eq 0) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'No users in this tenant have a phone number registered as an authentication method.'
        return $null
    }

    Write-Verbose "Reading phone authentication methods for $($usersWithPhone.Count) user(s) via batched Graph requests."
    $phoneUris = @($usersWithPhone | ForEach-Object { "users/$($_.id)/authentication/phoneMethods" })
    $phoneMethods = @(Invoke-MtGraphRequest -RelativeUri $phoneUris -ErrorAction Stop)

    # Map normalized phone number -> dictionary of distinct userId -> user registration record
    $accountsByPhone = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    $sampleByPhone = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

    foreach ($method in $phoneMethods) {
        if (-not $method -or [string]::IsNullOrWhiteSpace([string]$method.phoneNumber)) {
            continue
        }

        $userId = $null
        $context = [string]$method.'@odata.context'
        if ($context -match "users\('([^']+)'\)") {
            $userId = [System.Uri]::UnescapeDataString($Matches[1])
        } elseif ($usersWithPhone.Count -eq 1) {
            $userId = [string]$usersWithPhone[0].id
        }

        if ([string]::IsNullOrWhiteSpace($userId)) {
            continue
        }

        $rawPhone = ([string]$method.phoneNumber).Trim()
        if ($rawPhone.Contains('*')) {
            Add-MtTestResultDetail -Investigate -Result 'Microsoft Graph returned masked phone numbers (for example, when running as an Authentication Administrator), so shared MFA phone numbers cannot be reliably compared. Re-run this test with a role that can read full phone numbers, such as Global Reader.'
            return $null
        }
        $normalizedPhone = ($rawPhone -replace '[\s\-\(\)\.]', '').ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($normalizedPhone)) {
            continue
        }

        if (-not $accountsByPhone.ContainsKey($normalizedPhone)) {
            $accountsByPhone[$normalizedPhone] = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $sampleByPhone[$normalizedPhone] = $rawPhone
        }

        $userMap = $accountsByPhone[$normalizedPhone]
        if (-not $userMap.ContainsKey($userId)) {
            $userInfo = if ($userById.ContainsKey($userId)) {
                $userById[$userId]
            } else {
                [pscustomobject]@{ id = $userId; userDisplayName = $userId; userPrincipalName = $userId }
            }
            $userMap[$userId] = $userInfo
        }
    }

    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $accountsByPhone.GetEnumerator()) {
        $userMap = $entry.Value
        if ($userMap.Count -gt $MaximumAccountsPerPhoneNumber) {
            $accounts = @($userMap.Values | Sort-Object -Property userPrincipalName, id)
            $findings.Add([pscustomobject]@{
                    NormalizedPhone = $entry.Key
                    RawPhone        = $sampleByPhone[$entry.Key]
                    AccountCount    = $accounts.Count
                    Accounts        = $accounts
                })
        }
    }

    if ($findings.Count -eq 0) {
        $summary = "Well done. Checked $($usersWithPhone.Count) user account(s) with registered phone authentication methods; no MFA phone number is shared across more than $MaximumAccountsPerPhoneNumber accounts."
        Add-MtTestResultDetail -Result $summary
        return $true
    }

    $orderedFindings = @($findings | Sort-Object -Property @{ Expression = 'AccountCount'; Descending = $true }, @{ Expression = 'NormalizedPhone'; Ascending = $true })
    $portalBase = if ($__MtSession -and $__MtSession.AdminPortalUrl -and $__MtSession.AdminPortalUrl.Azure) {
        $__MtSession.AdminPortalUrl.Azure
    } else {
        $null
    }

    $resultMarkdown = "Found $($orderedFindings.Count) MFA phone number(s) registered on more than $MaximumAccountsPerPhoneNumber user accounts.`n`n"
    $resultMarkdown += "| Phone number | Accounts | Users |`n"
    $resultMarkdown += "| --- | --- | --- |`n"

    foreach ($finding in $orderedFindings) {
        # Mask middle digits while keeping country prefix / last 4 digits and any extension for identification.
        $raw = $finding.RawPhone
        $ext = ''
        $base = $raw
        if ($raw -match '^(?<base>.*?)(?<ext>\s*(?:x|ext\.?)\s*\d+)$') {
            $base = $Matches['base'].Trim()
            $ext = ' ' + $Matches['ext'].Trim()
        }
        $compact = $base -replace '[\s\-\(\)\.]', ''
        $masked = if ($compact.Length -ge 7) {
            $prefixLen = if ($compact.StartsWith('+')) { 2 } else { 0 }
            $prefix = if ($prefixLen -gt 0) { $compact.Substring(0, $prefixLen) } else { '' }
            $suffix = $compact.Substring($compact.Length - 4)
            $maskLen = [System.Math]::Max(3, $compact.Length - $prefixLen - 4)
            "$prefix$('*' * $maskLen)$suffix$ext"
        } elseif ($compact.Length -gt 2) {
            "$('*' * ($compact.Length - 2))$($compact.Substring($compact.Length - 2))$ext"
        } else {
            "****$ext"
        }

        $userLinks = foreach ($acc in $finding.Accounts) {
            $label = if (-not [string]::IsNullOrWhiteSpace([string]$acc.userPrincipalName)) {
                [string]$acc.userPrincipalName
            } elseif (-not [string]::IsNullOrWhiteSpace([string]$acc.userDisplayName)) {
                [string]$acc.userDisplayName
            } else {
                [string]$acc.id
            }
            $safeLabel = Get-MtSafeMarkdown $label
            if ($portalBase -and -not [string]::IsNullOrWhiteSpace([string]$acc.id)) {
                "[$safeLabel]($portalBase#view/Microsoft_AAD_UsersAndTenants/UserProfileMenuBlade/~/AuthenticationMethods/userId/$($acc.id))"
            } else {
                $safeLabel
            }
        }

        $safeMasked = ($masked -replace '[`|\r\n]', '')
        $resultMarkdown += "| ``$safeMasked`` | $($finding.AccountCount) | $($userLinks -join ', ') |`n"
    }

    Add-MtTestResultDetail -Result $resultMarkdown.TrimEnd("`n")
    return $false
}
