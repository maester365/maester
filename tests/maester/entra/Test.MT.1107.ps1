function Test-MtEntitlementManagementDeletedGroups {
    <#
    .SYNOPSIS
    Checks if Entra ID Governance access packages or catalogs reference deleted groups

    .DESCRIPTION
    MT.1107 - Access packages and catalogs should not reference deleted groups

    This test identifies access packages and catalogs in Microsoft Entra ID Governance
    that reference Entra ID groups which have been deleted. Deleted group references can cause:
    - Unexpected access provisioning failures
    - Configuration inconsistencies
    - Approval workflow issues
    - Compliance and audit concerns

    The test performs comprehensive checks across:
    - Access package resource assignments (groups assigned as resources)
    - Access package assignment policies (groups configured as approvers)
    - Access package catalog resources (groups registered in catalogs)

    For deleted groups still in the recycle bin, the test retrieves the actual group name
    to provide clear identification of which groups need attention.

    Learn more:
    https://maester.dev/docs/tests/MT.1107

    .EXAMPLE
    Test-MtEntitlementManagementDeletedGroups

    Returns $true if all access packages and catalogs reference only active groups

    .LINK
    https://maester.dev/docs/commands/Test-MtEntitlementManagementDeletedGroups
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Groups is the resource type being tested')]
    [MaesterTest(
        Id = 'MT.1107',
        Title = 'Access packages and catalogs should not reference deleted groups.',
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
        Contributor = 'JeanPhilippeGeorge'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    # Get all access packages
    $accessPackages = Invoke-MtGraphRequest -RelativeUri "identityGovernance/entitlementManagement/accessPackages" -ApiVersion beta

    # Check if access packages exist
    $packages = @()
    if ($accessPackages -is [Array]) {
        $packages = $accessPackages
    } elseif ($null -ne $accessPackages.value) {
        $packages = $accessPackages.value
    } elseif ($null -ne $accessPackages) {
        $packages = @($accessPackages)
    }

    if ($packages.Count -eq 0) {
        $testResult = "✅ No access packages found in the tenant."
        Add-MtTestResultDetail -Result $testResult
        return $true
    }

    $packageIds = @($packages.id | Where-Object { $_ })
    $policiesByPackage = Get-MtEntitlementManagementData -Resource Policy -Id $packageIds -UseLegacyPackageUri
    $scopesByPackage = Get-MtEntitlementManagementData -Resource RoleScope -Id $packageIds
    $groupReferences = [System.Collections.Generic.List[object]]::new()

    # Keep the original order of references for the report, including repeated references.
    foreach ($package in $packages) {
        $packageId = if ($package.id) { $package.id } else { $package.PSObject.Properties['id'].Value }

        if ([string]::IsNullOrEmpty($packageId)) {
            Write-Verbose "Skipping package without ID: $($package.displayName)"
            continue
        }

        $packageName = if ($package.displayName) { $package.displayName } else { $package.PSObject.Properties['displayName'].Value }
        Write-Verbose "Checking access package: $packageName (ID: $packageId)"

        try {
            foreach ($policy in $policiesByPackage[$packageId]) {
                foreach ($stage in $policy.requestApprovalSettings.approvalStages) {
                    foreach ($approver in $stage.primaryApprovers) {
                        if ($approver.'@odata.type' -ne '#microsoft.graph.groupMembers') { continue }

                        # The beta API, which this check reads, names the group in id. v1.0 names it groupId.
                        $approverGroupId = if ($approver.id) { $approver.id } else { $approver.groupId }
                        # An approver that names no group has no group to look up.
                        if (!$approverGroupId) { continue }

                        $groupReferences.Add([PSCustomObject]@{
                                Type                = "Access Package"
                                Name                = $packageName
                                Id                  = $packageId
                                DeletedGroupId      = $approverGroupId
                                Context             = "Approval Stage Primary Approver"
                                # The policy keeps the name of the group in description.
                                ResourceDisplayName = $approver.description
                            })
                    }
                }
            }
        } catch {
            Write-Verbose "Could not retrieve assignment policies for access package: $packageName"
        }

        try {
            foreach ($resource in $scopesByPackage[$packageId]) {
                $resourceScope = $resource.accessPackageResourceScope
                $resourceType = if ($resourceScope.originSystem) { $resourceScope.originSystem } else { $resourceScope.PSObject.Properties['originSystem'].Value }
                $groupId = if ($resourceScope.originId) { $resourceScope.originId } else { $resourceScope.PSObject.Properties['originId'].Value }
                $resourceDisplayName = if ($resourceScope.displayName) { $resourceScope.displayName } else { $resourceScope.PSObject.Properties['displayName'].Value }

                if ($resourceType -eq 'AadGroup' -and $groupId) {
                    $groupReferences.Add([PSCustomObject]@{
                            Type                = "Access Package"
                            Name                = $packageName
                            Id                  = $packageId
                            DeletedGroupId      = $groupId
                            Context             = "Resource Assignment"
                            ResourceDisplayName = $resourceDisplayName
                        })
                }
            }
        } catch {
            Write-Verbose "Could not retrieve resources for access package: $packageName"
        }
    }

    try {
        $catalogs = Invoke-MtGraphRequest -RelativeUri "identityGovernance/entitlementManagement/accessPackageCatalogs" -ApiVersion beta

        $catalogArray = @()
        if ($catalogs -is [Array]) {
            $catalogArray = $catalogs
        } elseif ($null -ne $catalogs.value) {
            $catalogArray = $catalogs.value
        } elseif ($null -ne $catalogs) {
            $catalogArray = @($catalogs)
        }

        $catalogIds = @(foreach ($catalog in $catalogArray) { [string]$catalog.id })
        $resourcesByCatalog = Get-MtEntitlementManagementData -Resource CatalogResource -Id $catalogIds
        foreach ($catalog in $catalogArray) {
            Write-Verbose "Checking catalog: $($catalog.displayName)"

            foreach ($resource in $resourcesByCatalog[[string]$catalog.id]) {
                # A resource without an originId names no group to look up.
                if (($resource.resourceType -eq 'AadGroup' -or $resource.originSystem -eq 'AadGroup') -and $resource.originId) {
                    $groupReferences.Add([PSCustomObject]@{
                            Type                = "Catalog"
                            Name                = $catalog.displayName
                            Id                  = $catalog.id
                            DeletedGroupId      = $resource.originId
                            Context             = "Catalog Resource"
                            ResourceDisplayName = $resource.displayName
                        })
                }
            }
        }
    } catch {
        Write-Verbose "Could not retrieve access package catalogs: $_"
    }

    $groupIds = @(foreach ($reference in $groupReferences) { [string]$reference.DeletedGroupId })
    # A group Graph does not find is a deleted group. Any other failure, such as a 403, ends the check in an error:
    # a group that could not be read is not known to be deleted.
    $groupsById = Get-MtEntitlementManagementData -Resource Group -Id $groupIds -ThrowUnlessNotFound

    # A deleted group is looked up in the recycle bin, which gives the name of a group that can still be restored.
    $deletedItemIds = [System.Collections.Generic.List[string]]::new()
    $deletedGroupsFound = @(foreach ($reference in $groupReferences) {
            $groupId = [string]$reference.DeletedGroupId
            $group = $groupsById[$groupId]
            if ($group -and $group.id) { continue }
            if (!$groupsById.ContainsKey($groupId)) { $deletedItemIds.Add($groupId) }
            $reference
        })

    $deletedItemsById = Get-MtEntitlementManagementData -Resource DeletedGroup -Id $deletedItemIds.ToArray()
    foreach ($reference in $deletedGroupsFound) {
        $groupId = [string]$reference.DeletedGroupId
        $deletedGroupName = $deletedItemsById[$groupId].displayName
        if (!$groupsById.ContainsKey($groupId) -and $deletedGroupName) {
            $reference.ResourceDisplayName = $deletedGroupName
        }
    }

    # Evaluate results
    $result = $deletedGroupsFound.Count -eq 0

    if ($result) {
        $testResult = "✅ All access packages and catalogs reference only active groups."
        Add-MtTestResultDetail -Result $testResult
    } else {
        $accessPackageIssues = $deletedGroupsFound | Where-Object { $_.Type -eq "Access Package" }
        $catalogIssues = $deletedGroupsFound | Where-Object { $_.Type -eq "Catalog" }

        $realIssuesCount = $accessPackageIssues.Count + $catalogIssues.Count

        $testResult = "❌ Found $realIssuesCount reference(s) to deleted groups:`n`n"

        $issuesByGroup = $deletedGroupsFound | Group-Object DeletedGroupId

        foreach ($grouping in $issuesByGroup) {
            $deletedGroupId = $grouping.Name
            $groupDisplayName = ($grouping.Group | Select-Object -First 1).ResourceDisplayName
            if ([string]::IsNullOrEmpty($groupDisplayName)) {
                $groupDisplayName = "Unknown Group"
            }

            # The name comes from the tenant, so it is escaped like the names of the packages and catalogs below.
            $testResult += "### Deleted Group: **$(Get-MtSafeMarkdown $groupDisplayName)**`n"
            $testResult += "Group ID: ``$deletedGroupId```n`n"

            $catalogsForGroup = $grouping.Group | Where-Object { $_.Type -eq "Catalog" }
            $packagesForGroup = $grouping.Group | Where-Object { $_.Type -eq "Access Package" }

            if ($catalogsForGroup.Count -gt 0) {
                $testResult += "**Referenced in Catalog(s):**`n"
                foreach ($item in $catalogsForGroup) {
                    $testResult += "- [$(Get-MtSafeMarkdown $item.Name)](https://portal.azure.com/#view/Microsoft_Azure_ELMAdmin/CatalogBlade/catalogId/$($item.Id))`n"
                }
                $testResult += "`n"
            }

            if ($packagesForGroup.Count -gt 0) {
                $testResult += "**Referenced in Access Package(s):**`n"
                foreach ($item in $packagesForGroup) {
                    $testResult += "- [$(Get-MtSafeMarkdown $item.Name)](https://portal.azure.com/#view/Microsoft_Azure_ELMAdmin/EntitlementMenuBlade/~/overview/entitlementId/$($item.Id))`n"
                }
                $testResult += "`n"
            }
        }

        $testResult += "---`n**Remediation:** Review and update access packages and catalogs to remove references to deleted groups, or restore the groups if needed.`n"

        Add-MtTestResultDetail -Result $testResult
    }

    return $result

}
