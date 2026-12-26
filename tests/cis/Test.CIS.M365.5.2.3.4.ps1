function Test-MtCisAllMembersMfaCapable {
    <#
    .SYNOPSIS
        Checks that every member user is registered for a method that can satisfy multifactor authentication.

    .DESCRIPTION
        Lists member users that are not MFA capable in the authentication methods registration report. The Microsoft Entra Connect synchronization account and agent users (Agent ID), which cannot register authentication methods, are ignored. Emergency access accounts are still checked, because Microsoft requires them to complete MFA, and are labelled in the result. A user without a usable second factor depends on the password alone.
        CIS Microsoft 365 Foundations Benchmark v7.0.0 (5.2.3.4, L1)

    .EXAMPLE
        Test-MtCisAllMembersMfaCapable

        Returns true if all member users are MFA capable.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.3.4
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.3.4',
        Title = 'Ensure all member users are ''MFA capable''',
        Product = 'entra',
        Feature = 'authentication-methods',
        Area = 'authentication',
        ResourceType = 'User',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1110.003'),
        Control = ('cis-m365:5.2.3.4', 'nist-800-53-r5:IA-2'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting. They are
        # labelled in the result, not skipped: Microsoft requires them to complete MFA at the admin portals.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    Write-Verbose 'Getting the user registration details report...'
    $filter = 'isMfaCapable eq false'
    $registrations = Invoke-MtGraphRequest -RelativeUri 'reports/authenticationMethods/userRegistrationDetails' -Filter $filter

    # Agent users (Agent ID) are member users that sign in with their parent agent identity's credentials and
    # cannot register authentication methods, so they can never be MFA capable (issue 3026). If they cannot be
    # read, they stay in the list: the check then fails on them rather than passing on data it never saw.
    $agentUserIds = @()
    try {
        $agentUserIds = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users/microsoft.graph.agentUser' -Select @('id') -ErrorAction Stop | ForEach-Object { [string]$_.id })
    } catch {
        Write-Verbose "Could not read agent users: $($_.Exception.Message)"
    }
    $emergencyAccessIds = @()
    if (@($EmergencyAccessAccounts | Where-Object { $_ }).Count -gt 0) {
        # The labels are optional: if a configured account cannot be resolved, report without them.
        try {
            $emergencyAccess = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts)
            $emergencyAccessIds = @($emergencyAccess | Where-Object { $_.Type -eq 'user' } | ForEach-Object { [string]$_.ObjectId })
            # Members of a configured emergency access group are labelled too.
            foreach ($group in ($emergencyAccess | Where-Object { $_.Type -eq 'group' })) {
                $emergencyAccessIds += @(Invoke-MtGraphRequest -RelativeUri "groups/$($group.ObjectId)/transitiveMembers" -Select 'id' -ErrorAction Stop | ForEach-Object { [string]$_.id })
            }
        } catch {
            Write-Verbose "Could not resolve the emergency access accounts: $($_.Exception.Message)"
        }
    }

    $notCapable = @($registrations | Where-Object {
            $_.userType -eq 'Member' -and
            $_.userDisplayName -notmatch 'On-Premises Directory Synchronization Service Account' -and
            [string]$_.id -notin $agentUserIds
        })

    # In a Multi-Tenant Organization (MTO) or B2B collaboration with inbound MFA trust enabled, external (#EXT#)
    # member users satisfy MFA in their home tenant and do not register local methods in the resource tenant (issue 3031).
    $trustedExternalExcluded = [System.Collections.Generic.List[object]]::new()
    $trustedHomeTenants = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $externalCandidates = @($notCapable | Where-Object { [string]$_.userPrincipalName -match '#EXT#@' })
    if ($externalCandidates.Count -gt 0) {
        $defaultTrustsMfa = $false
        $partnerMfaTrust = @{}
        $crossTenantReadSucceeded = $false
        try {
            $defaultPolicy = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'policies/crossTenantAccessPolicy/default' -ErrorAction Stop
            if ($defaultPolicy -and $defaultPolicy.inboundTrust -and $defaultPolicy.inboundTrust.isMfaAccepted -eq $true) {
                $defaultTrustsMfa = $true
            }
            $partners = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'policies/crossTenantAccessPolicy/partners' -ErrorAction Stop)
            foreach ($partner in $partners) {
                if ($partner -and $partner.tenantId -and $partner.inboundTrust -and $null -ne $partner.inboundTrust.isMfaAccepted) {
                    $partnerMfaTrust[[string]$partner.tenantId.ToLowerInvariant()] = [bool]$partner.inboundTrust.isMfaAccepted
                }
            }
            $crossTenantReadSucceeded = $true
        } catch {
            Write-Verbose "Could not read cross-tenant access policies for inbound MFA trust: $($_.Exception.Message)"
        }

        $hasAnyTrustedPartner = @($partnerMfaTrust.Values | Where-Object { $_ -eq $true }).Count -gt 0
        if ($crossTenantReadSucceeded -and ($defaultTrustsMfa -or $hasAnyTrustedPartner)) {
            $homeTenantByUserId = @{}
            $tenantIdByDomain = @{}
            $candidateUpnById = @{}
            foreach ($extCandidate in $externalCandidates) {
                if ($extCandidate -and $extCandidate.id) {
                    $candidateUpnById[[string]$extCandidate.id] = [string]$extCandidate.userPrincipalName
                }
            }
            $extUserIds = @($externalCandidates | ForEach-Object { [string]$_.id } | Where-Object { $_ } | Select-Object -Unique)
            if ($extUserIds.Count -gt 0) {
                try {
                    $extUsers = @(Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri 'users' -UniqueId $extUserIds -Select @('id', 'mail', 'userPrincipalName', 'identities') -ErrorAction Stop)
                    foreach ($extUser in $extUsers) {
                        if (-not $extUser -or -not $extUser.id) { continue }
                        $homeTenantId = $null
                        $isExternalEntraIdentity = $false
                        foreach ($identity in @($extUser.identities)) {
                            if (-not $identity) { continue }
                            if ($identity.signInType -ne 'userPrincipalName' -and [string]$identity.issuer -match '\b([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\b') {
                                $homeTenantId = $Matches[1].ToLowerInvariant()
                                break
                            }
                            if ([string]$identity.issuer -eq 'ExternalAzureAD') {
                                $isExternalEntraIdentity = $true
                            }
                        }

                        if (-not $homeTenantId -and $isExternalEntraIdentity) {
                            $homeDomain = $null
                            if ([string]$extUser.mail -match '@([^@\s]+)$') {
                                $homeDomain = $Matches[1].ToLowerInvariant()
                            } else {
                                $upnForDomain = if ($extUser.userPrincipalName) { [string]$extUser.userPrincipalName } elseif ($candidateUpnById.ContainsKey([string]$extUser.id)) { $candidateUpnById[[string]$extUser.id] } else { '' }
                                if ($upnForDomain -match '^(.+)#EXT#@') {
                                    $upnPrefix = $Matches[1]
                                    $lastUnderscore = $upnPrefix.LastIndexOf('_')
                                    if ($lastUnderscore -ge 0 -and $lastUnderscore -lt ($upnPrefix.Length - 1)) {
                                        $homeDomain = $upnPrefix.Substring($lastUnderscore + 1).ToLowerInvariant()
                                    }
                                }
                            }

                            if ($homeDomain -and $homeDomain -match '^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$') {
                                if (-not $tenantIdByDomain.ContainsKey($homeDomain)) {
                                    $tenantIdByDomain[$homeDomain] = $null
                                    try {
                                        $escapedDomain = $homeDomain -replace "'", "''"
                                        $tenantInfo = Invoke-MtGraphRequest -ApiVersion 'v1.0' -RelativeUri "tenantRelationships/findTenantInformationByDomainName(domainName='$escapedDomain')" -ErrorAction Stop
                                        if ($tenantInfo -and $tenantInfo.tenantId) {
                                            $tenantIdByDomain[$homeDomain] = [string]$tenantInfo.tenantId.ToLowerInvariant()
                                        }
                                    } catch {
                                        Write-Verbose "Could not resolve home tenant ID for external domain '$homeDomain': $($_.Exception.Message)"
                                    }
                                }
                                $homeTenantId = $tenantIdByDomain[$homeDomain]
                            }
                        }

                        if ($homeTenantId) {
                            $homeTenantByUserId[[string]$extUser.id] = $homeTenantId
                        }
                    }
                } catch {
                    Write-Verbose "Could not resolve identities for external member users: $($_.Exception.Message)"
                }
            }

            $remaining = [System.Collections.Generic.List[object]]::new()
            foreach ($candidate in $notCapable) {
                $isExternal = [string]$candidate.userPrincipalName -match '#EXT#@'
                if (-not $isExternal) {
                    $remaining.Add($candidate)
                    continue
                }
                $homeTenantId = if ($homeTenantByUserId.ContainsKey([string]$candidate.id)) { $homeTenantByUserId[[string]$candidate.id] } else { $null }
                $isTrusted = $false
                if ($homeTenantId) {
                    if ($partnerMfaTrust.ContainsKey($homeTenantId)) {
                        $isTrusted = $partnerMfaTrust[$homeTenantId]
                    } else {
                        $isTrusted = $defaultTrustsMfa
                    }
                }

                if ($isTrusted) {
                    $trustedExternalExcluded.Add($candidate)
                    $null = $trustedHomeTenants.Add($homeTenantId)
                } else {
                    $remaining.Add($candidate)
                }
            }
            $notCapable = $remaining.ToArray()
        }
    }

    $testResult = $notCapable.Count -eq 0

    $passText = 'All member users are registered for a method that can satisfy multifactor authentication.'
    $failText = "$($notCapable.Count) member user(s) are not MFA capable."
    $trustedSummary = ''
    if ($trustedExternalExcluded.Count -gt 0) {
        $tenantList = if ($trustedHomeTenants.Count -gt 0) {
            $formattedTenants = @($trustedHomeTenants | Sort-Object | ForEach-Object { '`' + (Get-MtSafeMarkdown -Text $_) + '`' }) -join ', '
            " ($formattedTenants)"
        } else { '' }
        $trustedSummary = "`n`nExcluded $($trustedExternalExcluded.Count) external (``#EXT#``) member user(s) from home tenant(s) with inbound MFA trust enabled in Cross-Tenant Access Settings$tenantList."
    }

    $resultMd = "| User | Administrator | Result | Note |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($user in ($notCapable | Sort-Object -Property isAdmin, userPrincipalName -Descending | Select-Object -First 50)) {
        $note = ''
        if ([string]$user.id -in $emergencyAccessIds) {
            $note = 'Emergency access account: Microsoft requires MFA for it at the admin portals, so register a passkey (FIDO2) or certificate-based authentication'
        }
        $resultMd += "| $(Get-MtSafeMarkdown -Text $user.userPrincipalName) | $($user.isAdmin) | ❌ Fail | $note |`n"
    }
    if ($notCapable.Count -gt 50) {
        $resultMd += "`nShowing 50 of $($notCapable.Count) users."
    }
    if ($testResult) {
        $resultMd = "| Member users that are not MFA capable | Result |`n| --- | --- |`n| 0 | ✅ Pass |`n"
    }

    if ($testResult) {
        $testResultMarkdown = "Well done. $passText$trustedSummary`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText$trustedSummary`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
