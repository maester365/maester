function Test-MtEntitlementManagementValidApprovers {
    <#
    .SYNOPSIS
    Checks if access package approval workflows have valid approvers

    .DESCRIPTION
    MT.1109 - Access package approval workflows must have valid approvers

    This test identifies Microsoft Entra ID Governance access package assignment policies with
    approval workflows that reference invalid approvers. Invalid approvers can cause:
    - Approval workflow failures
    - Access request timeouts
    - Broken automation flows
    - User frustration and support tickets

    The test checks each required approval stage separately. One enabled primary user or
    enabled direct user in a primary approver group is sufficient for that stage.
    Stages that rely only on managers or sponsors are reported but not evaluated.
    Graph lookup failures are reported without interrupting the remaining checks.

    Learn more:
    https://maester.dev/docs/tests/MT.1109

    .EXAMPLE
    Test-MtEntitlementManagementValidApprovers

    Returns $true if at least one stage is evaluated and all evaluated stages have valid approvers.

    .LINK
    https://maester.dev/docs/commands/Test-MtEntitlementManagementValidApprovers
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Approvers is the resource type being tested')]
    [MaesterTest(
        Id = 'MT.1109',
        Title = 'Access package approval workflows must have valid approvers.',
        Product = 'entra',
        Feature = 'identity-governance',
        Area = 'identity-lifecycle',
        ResourceType = 'AccessPackage',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'None',
        Service = 'Graph',
        License = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Author = 'nicowyss',
        Contributor = ('JeanPhilippeGeorge', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Inspect the collection before Graph's normal output flattens both a null value and [] to zero rows.
    # Packages and policies always require the complete collection.
    $readCollection = {
        param([string] $Uri)
        $request = @{ RelativeUri = $Uri; ApiVersion = 'beta'; ErrorAction = 'Stop' }
        $page = Invoke-MtGraphRequest @request -DisablePaging
        if ($page.value -isnot [System.Collections.IList]) { throw 'Invalid Graph collection.' }
        if ($page.'@odata.nextLink') { Invoke-MtGraphRequest @request } else { $page.value }
    }

    try {
        $packages = @(& $readCollection 'identityGovernance/entitlementManagement/accessPackages')
    } catch {
        if ($_.Exception.Response.StatusCode -notin 401, 403) { throw 'Could not read the access package collection.' }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $invalidApproversFound = @()
    $unverified = @()
    $readErrors = @()
    $memberNotes = ''
    $notedGroups = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $evaluatedStages = 0
    $stageNotes = ''
    $denied = @()
    $incomplete = @()

    # Collect primary groups across packages before evaluating any stage.
    $groupIds = [System.Collections.Generic.List[string]]::new()
    $policySets = foreach ($package in $packages) {
        $packageId = $package.id
        if ([string]::IsNullOrWhiteSpace($packageId)) {
            $readErrors += "Graph returned an access package without an ID."
            continue
        }

        $packageName = if ($package.displayName) { $package.displayName } else { $packageId }
        Write-Verbose "Checking access package: $packageName (ID: $packageId)"

        # Get assignment policies
        try {
            $policyArray = @(& $readCollection "identityGovernance/entitlementManagement/accessPackageAssignmentPolicies?`$filter=accessPackage/id eq '$packageId'")
        } catch {
            if ($_.Exception.Response.StatusCode -in 401, 403) {
                $denied += "Graph denied access while checking $(Get-MtSafeMarkdown $packageName)."
            } else {
                $readErrors += "Could not read assignment policies or approvers from Graph."
            }
            continue
        }

        $policies = foreach ($policy in $policyArray) {
            $policyName = if ($policy.displayName) { $policy.displayName } else { $policy.id }
            if ($policyName -like "*All members*" -and $policyName -like "*excluding guests*") { continue }
            $settings = $policy.requestApprovalSettings
            if ($settings.isApprovalRequired -is [bool] -and $settings.isApprovalRequired) {
                foreach ($stage in $settings.approvalStages) {
                    foreach ($approver in $stage.primaryApprovers) {
                        if ($approver.'@odata.type' -eq '#microsoft.graph.groupMembers') {
                            $id = if ($approver.groupId) { $approver.groupId } else { $approver.id }
                            $groupIds.Add($id)
                        }
                    }
                }
            }
            $policy
        }
        [pscustomobject]@{ PackageId = $packageId; PackageName = $packageName; Policies = $policies }
    }

    $groupErrors = @{}
    $groupsById = Get-MtEntitlementManagementData -Resource ApproverGroup -Id $groupIds.ToArray() -ErrorsById $groupErrors
    foreach ($set in $policySets) {
        $packageId = $set.PackageId
        $packageName = $set.PackageName
        try {
            foreach ($policy in $set.Policies) {
                $policyName = if ($policy.displayName) { $policy.displayName } else { $policy.id }
                Write-Verbose "Checking policy: $policyName"

                $requestApprovalSettings = $policy.requestApprovalSettings
                if ($requestApprovalSettings.isApprovalRequired -isnot [bool]) {
                    $readErrors += "Graph returned missing or invalid approval settings."
                    continue
                }
                if (!$requestApprovalSettings.isApprovalRequired) { continue }

                $approvalStages = $requestApprovalSettings.approvalStages
                if ($null -eq $approvalStages -or $approvalStages.Count -eq 0) {
                    $invalidApproversFound += [PSCustomObject]@{
                        PackageId       = $packageId
                        PackageName     = $packageName
                        PolicyName      = $policyName
                        Issue           = "No approval stages"
                        ApproverType    = "N/A"
                        ApproverDetails = "Approval required but no stages defined"
                    }
                    continue
                }

                # Check each approval stage
                $stageNumber = 0
                foreach ($stage in $approvalStages) {
                    $stageNumber++
                    $primaryApprovers = $stage.primaryApprovers
                    if ($null -eq $primaryApprovers -or $primaryApprovers.Count -eq 0) {
                        $invalidApproversFound += [PSCustomObject]@{
                            PackageId       = $packageId
                            PackageName     = $packageName
                            PolicyName      = $policyName
                            Issue           = "No primary approvers"
                            ApproverType    = "N/A"
                            ApproverDetails = "Stage has no approvers"
                        }
                        continue
                    }

                    # Primary approvers are alternatives within one stage. Check every group
                    # so a denied lookup cannot hide a valid approver or a confirmed failure.
                    $stageEnabled = $false
                    $stageInvalid = @()
                    $stageUnverified = @()
                    $stageDenied = @()
                    $stageIncomplete = @()
                    $stageErrors = @()
                    $requestTimeTypes = @()
                    foreach ($approver in $primaryApprovers) {
                        $approverType = $approver.'@odata.type'

                        switch ($approverType) {
                            '#microsoft.graph.singleUser' {
                                $userId = if ($approver.userId) { $approver.userId } elseif ($approver.id) { $approver.id } else {
                                    if ($approver.PSObject.Properties['userId']) { $approver.PSObject.Properties['userId'].Value } else { $approver.PSObject.Properties['id'].Value }
                                }

                                if ([string]::IsNullOrWhiteSpace($userId)) {
                                    $stageInvalid += [PSCustomObject]@{
                                        PackageId       = $packageId
                                        PackageName     = $packageName
                                        PolicyName      = $policyName
                                        Issue           = "User has no ID"
                                        ApproverType    = "User"
                                        ApproverDetails = "Invalid configuration"
                                    }
                                    continue
                                }

                                try {
                                    $user = Invoke-MtGraphRequest -RelativeUri "users/$userId" -ApiVersion beta -Select id, displayName, accountEnabled -ErrorAction Stop
                                    if ($user.id -ne $userId -or $user.accountEnabled -isnot [bool]) {
                                        $stageErrors += "Graph returned an invalid user account or account status."
                                        continue
                                    }
                                    if ($user.accountEnabled) {
                                        $stageEnabled = $true
                                        continue
                                    }
                                    $issue = "User disabled"
                                    $details = if ($user.displayName) { Get-MtSafeMarkdown $user.displayName } else { "ID: $userId" }
                                } catch {
                                    if ($_.Exception.Response.StatusCode -in 401, 403) {
                                        $stageDenied += "Graph denied access to user $(Get-MtSafeMarkdown $userId)."
                                        continue
                                    }
                                    if (!(Test-MtGraphNotFoundError -ErrorRecord $_)) {
                                        $stageErrors += "Could not read the user approver from Graph."
                                        continue
                                    }
                                    $issue = "User not found"
                                    $details = "ID: $userId"
                                }
                                $stageInvalid += [PSCustomObject]@{
                                    PackageId       = $packageId
                                    PackageName     = $packageName
                                    PolicyName      = $policyName
                                    Issue           = $issue
                                    ApproverType    = "User"
                                    ApproverDetails = $details
                                }
                            }

                            '#microsoft.graph.groupMembers' {
                                $groupId = if ($approver.groupId) { $approver.groupId } elseif ($approver.id) { $approver.id } else {
                                    if ($approver.PSObject.Properties['groupId']) { $approver.PSObject.Properties['groupId'].Value } else { $approver.PSObject.Properties['id'].Value }
                                }

                                if ([string]::IsNullOrWhiteSpace($groupId)) {
                                    $stageInvalid += [PSCustomObject]@{
                                        PackageId       = $packageId
                                        PackageName     = $packageName
                                        PolicyName      = $policyName
                                        Issue           = "Group has no ID"
                                        ApproverType    = "Group"
                                        ApproverDetails = "Invalid configuration"
                                    }
                                    continue
                                }

                                # The policy can still name the group when Graph refuses the group lookup.
                                $groupName = if ($approver.description) { Get-MtSafeMarkdown $approver.description } else { "ID: $(Get-MtSafeMarkdown $groupId)" }
                                $group = $null
                                $readingMoreMembers = $false
                                try {
                                    if ($groupErrors.ContainsKey($groupId)) { throw $groupErrors[$groupId] }
                                    $group = $groupsById[$groupId][0]
                                    if ($group.id -ne $groupId) {
                                        $stageErrors += "Graph returned an invalid approval group ID."
                                        continue
                                    }
                                    if ($group.displayName) { $groupName = Get-MtSafeMarkdown $group.displayName }
                                    $request = @{ RelativeUri = "groups/$groupId/members"; ApiVersion = 'beta'; ErrorAction = 'Stop' }
                                    # Directory expansions usually stop at 20 without a next link. A proven
                                    # enabled user is sufficient even when the expansion may be incomplete.
                                    $useExpansion = $group.members -is [System.Collections.IList] -and $group.members.Count -lt 20
                                    foreach ($member in $group.members) {
                                        if ($member.'@odata.type' -ne '#microsoft.graph.user') { continue }
                                        if ($null -eq $member.accountEnabled) { $useExpansion = $false }
                                        if ($member.accountEnabled -is [bool] -and $member.accountEnabled -and ![string]::IsNullOrWhiteSpace($member.id)) {
                                            $useExpansion = $true
                                            break
                                        }
                                    }
                                    $page = if ($useExpansion) {
                                        @{ value = $group.members }
                                    } else {
                                        Invoke-MtGraphRequest @request -DisablePaging -Select id, accountEnabled
                                    }
                                    $seenQueries = [System.Collections.Generic.HashSet[string]]::new()
                                    $memberCount = 0

                                    # Graph can return directory objects with only their ID and type when access is limited.
                                    $hasEnabledUser = $false
                                    $hasDisabledUser = $false
                                    $unknown = $false
                                    $nested = $false
                                    $missingIdentity = $false
                                    $invalidAccountStatus = $false
                                    while ($true) {
                                        if ($page.value -isnot [System.Collections.IList]) { throw 'Invalid group member collection.' }
                                        $memberCount += $page.value.Count
                                        foreach ($member in $page.value) {
                                            if ([string]::IsNullOrWhiteSpace($member.id) -or [string]::IsNullOrWhiteSpace($member.'@odata.type')) {
                                                $missingIdentity = $true
                                            } elseif ($member.'@odata.type' -eq '#microsoft.graph.group') {
                                                $nested = $true
                                            } elseif ($member.'@odata.type' -eq '#microsoft.graph.user') {
                                                if ($null -eq $member.accountEnabled) {
                                                    $unknown = $true
                                                } elseif ($member.accountEnabled -isnot [bool]) {
                                                    $invalidAccountStatus = $true
                                                } elseif ($member.accountEnabled) {
                                                    $hasEnabledUser = $true
                                                } else {
                                                    $hasDisabledUser = $true
                                                }
                                            } elseif ($member.'@odata.type' -notin '#microsoft.graph.device', '#microsoft.graph.servicePrincipal', '#microsoft.graph.orgContact') {
                                                $unknown = $true
                                            }
                                        }

                                        if ($hasEnabledUser -or !$page.'@odata.nextLink') { break }

                                        # Keep the configured Graph endpoint and the group path. Copy the continuation
                                        # parameters without splitting a skip token at its padding characters.
                                        $next = [uri] $page.'@odata.nextLink'
                                        if (!$next.IsAbsoluteUri -or !$next.AbsolutePath.EndsWith("/beta/$($request.RelativeUri)", [StringComparison]::OrdinalIgnoreCase) -or
                                            !$next.Query -or !$seenQueries.Add($next.Query)) {
                                            throw 'Invalid group member continuation.'
                                        }
                                        $query = @{}
                                        foreach ($pair in $next.Query.Substring(1).Split('&')) {
                                            $name, $value = $pair -split '=', 2
                                            $query.Add($name, [System.Net.WebUtility]::UrlDecode($value))
                                        }
                                        $readingMoreMembers = $true
                                        $page = Invoke-MtGraphRequest @request -DisablePaging -QueryParameters $query
                                        $readingMoreMembers = $false
                                    }
                                } catch {
                                    if ($_.Exception.Response.StatusCode -in 401, 403) {
                                        $stageDenied += "Graph denied access to group $groupName."
                                        continue
                                    }
                                    if ($readingMoreMembers) {
                                        $stageIncomplete += "Could not read all members of $groupName from Graph."
                                        continue
                                    }
                                    if ($null -ne $group -or !(Test-MtGraphNotFoundError -ErrorRecord $_)) {
                                        $label = if ($group.displayName -or $approver.description) { $groupName } else { 'an unnamed approver group' }
                                        $stageErrors += "Could not read $label or its members from Graph."
                                        continue
                                    }
                                }

                                if ($null -eq $group) {
                                    $issue = "Group not found"
                                } else {
                                    $incompleteData = $missingIdentity -or $invalidAccountStatus
                                    if ($hasEnabledUser) {
                                        $stageEnabled = $true
                                        # A nested group can only add approvers, so it needs no note. The same group can
                                        # satisfy several stages, so the note about unclear members is added once.
                                        if (($unknown -or $incompleteData) -and $notedGroups.Add($groupId)) {
                                            $otherMembers = @(
                                                if ($unknown) { "members whose account status Graph didn't return" }
                                                if ($incompleteData) { 'members with incomplete data from Graph' }
                                            )
                                            $detail = if ($unknown) { "It also has $($otherMembers -join ' and ')" } else { 'Graph returned some members with incomplete data' }
                                            $memberNotes += "`n`n$groupName has an enabled direct user, which satisfies the stage. $detail."
                                        }
                                        continue
                                    }
                                    if ($nested) {
                                        # Members of nested groups can approve, so look for an enabled user at any depth.
                                        # One advanced query answers it; the session cache keeps it to one call per group.
                                        try {
                                            $transitive = Invoke-MtGraphRequest -RelativeUri "groups/$groupId/transitiveMembers/microsoft.graph.user" -ApiVersion beta `
                                                -Filter 'accountEnabled eq true' -Select id -QueryParameters @{ '$count' = 'true'; '$top' = '1' } -DisablePaging -ErrorAction Stop
                                        } catch {
                                            if ($_.Exception.Response.StatusCode -in 401, 403) {
                                                $stageDenied += "Graph denied access to the nested members of $groupName."
                                            } else {
                                                $stageErrors += "Could not read the nested members of $groupName from Graph."
                                            }
                                            continue
                                        }
                                        if ($transitive.value -isnot [System.Collections.IList]) {
                                            $stageErrors += "Graph returned an invalid nested member collection for $groupName."
                                            continue
                                        }
                                        if ($transitive.value.Count -gt 0) {
                                            if ([string]::IsNullOrWhiteSpace($transitive.value[0].id)) {
                                                $stageErrors += "Graph returned a nested member without an ID for $groupName."
                                            } else {
                                                $stageEnabled = $true
                                            }
                                            continue
                                        }
                                        # An empty page with a next link doesn't prove that no enabled user exists.
                                        if ($transitive.'@odata.nextLink') {
                                            $stageIncomplete += "Could not read all nested members of $groupName from Graph."
                                            continue
                                        }
                                    }
                                    if ($unknown -or $incompleteData) {
                                        $detail = if ($nested) {
                                            "No enabled user could be verified in $groupName or its nested groups"
                                        } else {
                                            "No enabled direct user could be verified in $groupName"
                                        }
                                        $reasons = @(
                                            if ($unknown) { 'account status not returned for some members' }
                                            if ($missingIdentity) { 'incomplete data for a member with a missing ID or type' }
                                            if ($invalidAccountStatus) { 'incomplete data for a member with an invalid account status' }
                                        )
                                        $detail += " ($($reasons -join ', '))."
                                        if ($incompleteData) { $stageErrors += $detail } else { $stageUnverified += $detail }
                                        continue
                                    }
                                    $issue = if ($nested) {
                                        "No enabled users, including nested groups"
                                    } elseif ($memberCount -eq 0) {
                                        "Group has no members"
                                    } elseif ($hasDisabledUser) {
                                        "All user members are disabled"
                                    } else {
                                        "Group has no user members"
                                    }
                                }

                                $stageInvalid += [PSCustomObject]@{
                                    PackageId       = $packageId
                                    PackageName     = $packageName
                                    PolicyName      = $policyName
                                    Issue           = $issue
                                    ApproverType    = "Group"
                                    ApproverDetails = $groupName
                                }
                            }

                            '#microsoft.graph.requestorManager' { $requestTimeTypes += 'requestorManager' }
                            '#microsoft.graph.internalSponsors' { $requestTimeTypes += 'internalSponsors' }
                            '#microsoft.graph.externalSponsors' { $requestTimeTypes += 'externalSponsors' }

                            default {
                                if ([string]::IsNullOrWhiteSpace($approverType)) {
                                    $stageErrors += "Graph returned a missing approver type."
                                } else {
                                    $stageUnverified += "Unrecognized approver type for $(Get-MtSafeMarkdown $packageName)."
                                }
                            }
                        }
                    }

                    if ($requestTimeTypes.Count -eq $primaryApprovers.Count) {
                        $types = ($requestTimeTypes | Select-Object -Unique) -join ', '
                        $stageNotes += "`n`nStage $stageNumber of $(Get-MtSafeMarkdown $policyName) in $(Get-MtSafeMarkdown $packageName) was not evaluated. Approvers are resolved at request time ($types)."
                        continue
                    }

                    $evaluatedStages++
                    if ($stageEnabled) {
                        foreach ($note in ($stageDenied + $stageIncomplete + $stageErrors + $stageUnverified)) {
                            $memberNotes += "`n`n$note"
                        }
                        continue
                    }
                    $invalidApproversFound += $stageInvalid
                    $unverified += $stageUnverified
                    $denied += $stageDenied
                    $incomplete += $stageIncomplete
                    $readErrors += $stageErrors
                }
            }
        } catch {
            if ($_.Exception.Response.StatusCode -in 401, 403) {
                $denied += "Graph denied access while checking $(Get-MtSafeMarkdown $packageName)."
            } else {
                # Graph exceptions can contain the request URI and the full response body.
                $readErrors += "Could not read assignment policies or approvers from Graph."
            }
        }
    }

    # Keep a confirmed finding even if another lookup failed.
    if ($readErrors.Count -gt 0) {
        if ($invalidApproversFound.Count -eq 0) {
            # Record the reasons before PowerShell wraps the exception to the console width.
            $message = ($readErrors | Select-Object -Unique) -join ' '
            Add-MtTestResultDetail -Result "Error. $message$stageNotes"
            throw $message
        }
        $unverified += $readErrors
    }
    $memberNotes += $stageNotes
    $review = if ($unverified.Count -gt 0 -or $denied.Count -gt 0 -or $incomplete.Count -gt 0) {
        "Could not verify all approvers.`n`n- $(($unverified + $denied + $incomplete) -join "`n- ")"
    }
    if ($invalidApproversFound.Count -eq 0) {
        if ($incomplete.Count -gt 0 -and $unverified.Count -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Graph did not return all approval group members.' -Result ($review + $memberNotes)
            return $null
        }
        if ($denied.Count -gt 0 -and $unverified.Count -eq 0) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result ($review + $memberNotes)
            return $null
        }
        if ($review) {
            Add-MtTestResultDetail -Result ($review + $memberNotes) -Investigate
            return $null
        }
        if ($evaluatedStages -eq 0) {
            $reason = if ($stageNotes) {
                'No approval stages can be evaluated because all primary approvers are resolved at request time.'
            } else {
                'No access package policies require approval.'
            }
            Add-MtTestResultDetail -SkippedBecause NotApplicable -Result "Skipped. $reason$stageNotes"
            return $null
        }
        $testResult = if ($stageNotes) {
            "✅ All evaluated approval stages have valid approvers."
        } else {
            "✅ All approval workflows have valid approvers.`n`nChecked $($packages.Count) access package(s)."
        }
        Add-MtTestResultDetail -Result ($testResult + $memberNotes)
        return $true
    } else {
        $groupedByPackage = $invalidApproversFound | Group-Object -Property PackageId

        $testResult = "❌ Found $($invalidApproversFound.Count) invalid approver(s) across $($groupedByPackage.Count) access package(s):`n`n"

        $testResult += "| Access Package | Policy | Issue | Type | Details |`n"
        $testResult += "|---|---|---|---|---|`n"

        foreach ($item in $invalidApproversFound) {
            $packageLink = "https://portal.azure.com/#view/Microsoft_Azure_ELMAdmin/EntitlementMenuBlade/~/overview/entitlementId/$($item.PackageId)"
            $packageName = "[$(Get-MtSafeMarkdown $item.PackageName)]($packageLink)"

            $testResult += "| $packageName | $(Get-MtSafeMarkdown $item.PolicyName) | $($item.Issue) | $($item.ApproverType) | $($item.ApproverDetails) |`n"
        }

        if ($review) { $testResult += "`n$review`n" }
        $testResult += "`n**Remediation:** Update approval workflows to use valid, active approvers in the [Entra portal](https://portal.azure.com/#view/Microsoft_Azure_ELMAdmin).`n"

        Add-MtTestResultDetail -Result ($testResult + $memberNotes)
        return $false
    }

}
