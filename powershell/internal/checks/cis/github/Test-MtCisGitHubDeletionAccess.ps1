function Test-MtCisGitHubDeletionAccess {
    <#
    .SYNOPSIS
    Internal: Assesses CIS GH 1.2.3 (repository deletion) or 1.2.4 (issue deletion).

    .DESCRIPTION
    Reads the organization's members_can_delete_repositories or members_can_delete_issues setting.
    When members can delete, repository administrators hold the permission and the result is
    Investigate. When only organization owners can delete, the owners are checked against the
    approved owner list and the maximum owner count, each only when the user has set it. With
    neither set, the result is Investigate, because CIS asks for a review of who the owners are.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [ValidateSet('Repository', 'Issue')] [string] $Kind,
        [string[]] $ApprovedOwners = @(),
        [int] $MaximumOwners = 0
    )

    $id = if ($Kind -eq 'Repository') { 'CIS.GH.1.2.3' } else { 'CIS.GH.1.2.4' }
    $field = if ($Kind -eq 'Repository') { 'members_can_delete_repositories' } else { 'members_can_delete_issues' }
    $noun = if ($Kind -eq 'Repository') { 'repositories' } else { 'issues' }

    Write-Verbose "Retrieving GitHub organization settings for $id."
    $org = Get-MtGitHubOrganization
    if (-not (Test-MtGitHubObjectProperty -InputObject $org -PropertyName $field)) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "GitHub organization response did not include required field '$field'. This field is required to evaluate $id and may be missing because of permissions, plan, API version, or organization type."
        return $null
    }
    if ($org.$field -isnot [bool]) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "GitHub organization field '$field' is not true or false, so $id cannot tell who can delete $noun."
        return $null
    }

    $approved = @($ApprovedOwners | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })
    $maximum = [Math]::Max(0, $MaximumOwners)
    $configured = $approved.Count -gt 0 -or $maximum -gt 0

    $resultMarkdown = @"
$id automated evidence from ``GET /orgs/{org}``.

| Field | Actual | Expected |
| --- | --- | --- |
| ``$field`` | ``$($org.$field)`` | ``False`` |
"@

    if ($org.$field -eq $true) {
        $resultMarkdown += @"

Manual review required - ``$field`` is true, so repository administrators can delete $noun. CIS GH $($id.Substring(7)) audit requires verifying repository admin members are trusted and qualified; document the review, or turn the setting off so only organization owners can delete $noun.
"@
        if ($configured) {
            $resultMarkdown += "`n`nThe approved owner list and the maximum owner count apply only when organization owners alone can delete $noun."
        }
        Add-MtTestResultDetail -Result $resultMarkdown -Investigate
        return $null
    }

    if (-not $configured) {
        $resultMarkdown += @"

Manual review required - ``$field`` is false. CIS GH $($id.Substring(7)) audit still requires verifying organization owners are trusted and qualified; document the review. To check the owners automatically, set the ``ApprovedOwners`` or ``MaximumOwners`` parameter, or both, in a ``TestSettings`` row for $id.
"@
        Add-MtTestResultDetail -Result $resultMarkdown -Investigate
        return $null
    }

    $evidence = Get-MtGitHubOrganizationOwner
    $owners = @($evidence.Data)
    $usable = $evidence.CollectionIntegrityValid -and $evidence.PaginationComplete -and $evidence.ContentKind -eq 'Array' -and
        $owners.Count -gt 0 -and @($owners | Where-Object { $_.login -isnot [string] -or [string]::IsNullOrWhiteSpace($_.login) }).Count -eq 0
    if (-not $usable) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The complete list of organization owners could not be read from ``GET /orgs/{org}/members?role=admin``. Listing owners needs an organization owner, or a token with the Members: read organization permission."
        return $null
    }

    $unapproved = @()
    $ownerRows = foreach ($owner in $owners) {
        $isApproved = $approved.Count -eq 0 -or ($approved -contains $owner.login) -or ($null -ne $owner.id -and $approved -contains [string]$owner.id)
        if (-not $isApproved) { $unapproved += $owner }
        $status = if ($approved.Count -eq 0) { 'Not checked' } elseif ($isApproved) { 'Approved' } else { 'Not approved' }
        "| $(Get-MtSafeMarkdown -Text $owner.login) | $status |"
    }
    $overMaximum = $maximum -gt 0 -and $owners.Count -gt $maximum
    $passed = $unapproved.Count -eq 0 -and -not $overMaximum

    $checks = @()
    if ($approved.Count -gt 0) { $checks += "every owner is in ``ApprovedOwners`` ($($unapproved.Count) not approved)" }
    if ($maximum -gt 0) { $checks += "there are at most $maximum owners ($($owners.Count) found)" }
    $summary = if ($passed) {
        "Well done. Only organization owners can delete $noun, and $($checks -join ', and ')."
    } else {
        "Only organization owners can delete $noun, but the owners do not meet the configured limits. The test checks that $($checks -join ', and '). Remove owners who do not need the role, or add trusted and qualified owners to the approved list."
    }

    $resultMarkdown += @"

$summary

| Organization owner | Approved list |
| --- | --- |
$($ownerRows -join "`n")
"@
    Add-MtTestResultDetail -Result $resultMarkdown
    return $passed
}
