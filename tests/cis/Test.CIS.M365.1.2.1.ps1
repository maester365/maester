function Test-MtCis365PublicGroup {
    <#
    .SYNOPSIS
    Checks if there are public groups

    .DESCRIPTION
    Ensure that only organizationally managed and approved public groups exist.
    Only Microsoft 365 (unified) groups are evaluated, matching the CIS audit procedure.
    A public group whose object ID is listed in AllowedGroups is shown as approved and does not fail the check.
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (1.2.1, L2)

    .EXAMPLE
    Test-MtCis365PublicGroup

    Returns true if no public Microsoft 365 groups are found

    .EXAMPLE
    Test-MtCis365PublicGroup -AllowedGroups '00000000-0000-0000-0000-000000000001'

    Returns true if the only public Microsoft 365 group is the approved group with that object ID

    .LINK
    https://maester.dev/docs/commands/Test-MtCis365PublicGroup
    #>
    [MaesterTest(
        Id = 'CIS.M365.1.2.1',
        Title = 'Ensure that only organizationally managed/approved public groups exist',
        Product = 'microsoft-365',
        RelatedProduct = 'entra',
        Feature = 'teams-and-groups',
        Area = 'access-control',
        ResourceType = 'Group',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1213.002',
        Control = ('cis-m365:1.2.1', 'nist-800-53-r5:AC-3', 'secure-score:aad_managed_approved_public_groups_only'),
        Service = 'Graph',
        Author = 'NZLostboy',
        Contributor = ('thomas-s-schmidt', 'Mynster9361', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Object IDs of the public Microsoft 365 groups the organization has approved. They stay in the result, marked as approved, and do not fail the check.
        [MaesterParameter(Kind = 'Entra.Group')]
        [Alias('ApprovedGroups')]
        [string[]] $AllowedGroups = @()
    )

    Write-Verbose 'Getting all Microsoft 365 Groups'
    $365GroupList = Invoke-MtGraphRequest -RelativeUri 'groups' -ApiVersion v1.0 -Filter "groupTypes/any(c:c eq 'Unified')"

    Write-Verbose 'Filtering out private 365 groups'
    $result = @($365GroupList | Where-Object { $_.visibility -eq 'Public' })

    # Object IDs are compared without case. Blank and repeated entries are ignored.
    $approvedIds = [System.Collections.Generic.List[string]]::new()
    $approvedSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($approvedGroup in @($AllowedGroups)) {
        if ([string]::IsNullOrWhiteSpace($approvedGroup)) { continue }
        $approvedGroup = $approvedGroup.Trim()
        if ($approvedSet.Add($approvedGroup)) { $approvedIds.Add($approvedGroup) }
    }

    $approvedPublic = @($result | Where-Object { $approvedSet.Contains([string]$_.id) })
    $unapprovedPublic = @($result | Where-Object { -not $approvedSet.Contains([string]$_.id) })
    $publicIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($group in $result) { [void]$publicIds.Add([string]$group.id) }
    $unknownIds = @($approvedIds | Where-Object { -not $publicIds.Contains($_) })

    $testResult = $unapprovedPublic.Count -eq 0

    if ($result.Count -eq 0) {
        $testResultMarkdown = "Well done. Your tenant has no public 365 groups:`n`n%TestResult%"
    } elseif ($testResult) {
        if ($result.Count -eq 1) {
            $testResultMarkdown = "Well done. Your tenant has 1 public 365 group, listed in AllowedGroups:`n`n%TestResult%"
        } else {
            $testResultMarkdown = "Well done. Your tenant has $($result.Count) public 365 groups, all listed in AllowedGroups:`n`n%TestResult%"
        }
    } elseif ($approvedPublic.Count -gt 0) {
        $testResultMarkdown = "Your tenant has $($result.Count) public 365 groups, $($unapprovedPublic.Count) of them not in AllowedGroups:`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Your tenant has $($result.Count) public 365 groups:`n`n%TestResult%"
    }

    # Without AllowedGroups the table is the same as before. With it, each group shows whether it is approved,
    # and the groups that fail come first, so the 50-row limit never hides one.
    $showApproval = $approvedIds.Count -gt 0
    # $itemCount is used to limit the number of returned results shown in the table
    $itemCount = 0
    if ($showApproval) {
        $resultMd = "| Display Name | Approved | Test Result |`n"
        $resultMd += "| --- | --- | --- |`n"
    } else {
        $resultMd = "| Display Name | Group Public |`n"
        $resultMd += "| --- | --- |`n"
    }
    foreach ($item in @($unapprovedPublic) + @($approvedPublic)) {
        $itemCount += 1
        $approved = $approvedSet.Contains([string]$item.id)
        $itemResult = if ($approved) { '✅ Pass' } else { '❌ Fail' }
        # We are restricting the table output to 50 below as it could be extremely large
        if ($itemCount -lt 51) {
            if ($showApproval) {
                $resultMd += "| $(Get-MtSafeMarkdown $item.displayName) | $(if ($approved) { 'Yes' } else { 'No' }) | $($itemResult) |`n"
            } else {
                $resultMd += "| $(Get-MtSafeMarkdown $item.displayName) | $($itemResult) |`n"
            }
        }
    }
    # Add a limited results message if more than 6 results are returned
    if ($itemCount -gt 50) {
        $resultMd += "Results limited to 50`n"
    }

    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    # An approved ID that matches no public group is named, so an old exception does not go unnoticed.
    if ($unknownIds.Count -gt 0) {
        $unknownList = ($unknownIds | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ', '
        if ($unknownIds.Count -eq 1) {
            $testResultMarkdown += "`n**Note:** AllowedGroups lists 1 ID that matches no public Microsoft 365 group: $unknownList. Remove it, or check whether this group was deleted or made private.`n"
        } else {
            $testResultMarkdown += "`n**Note:** AllowedGroups lists $($unknownIds.Count) IDs that match no public Microsoft 365 group: $unknownList. Remove them, or check whether these groups were deleted or made private.`n"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
