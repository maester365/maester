function Test-MtIntuneRbacGroupsProtected {
    <#
    .Synopsis
    Checks if Intune RBAC groups are protected by Restricted Management Administrative Units or Role Assignable Groups.

    .Description
    This command checks if the security groups assigned in Intune RBAC roles are protected by Restricted Management Administrative Units or Role Assignable Groups.
    This is important to ensure that only authorized administrators can manage specific devices or users, enhancing the security of your Intune environment.

    .Example
    Test-MtIntuneRbacGroupsProtected

    .LINK
    https://maester.dev/docs/commands/Test-MtIntuneRbacGroupsProtected
    #>
  [MaesterTest(
      Id = 'MT.1103',
      Title = 'Ensure Intune RBAC groups are protected by Restricted Management Administrative Units or Role Assignable groups',
      Product = 'intune',
      RelatedProduct = 'entra',
      Feature = 'tenant-administration',
      Area = 'privileged-access',
      ResourceType = 'Group',
      Severity = 'High',
      UserImpact = 'Low',
      ImplementationCost = 'Medium',
      Mitre = 'T1098.003',
      Control = ('nist-800-53-r5:AC-6', 'nist-800-53-r5:AC-3'),
      Service = 'Graph',
      License = ('AAD_PREMIUM', 'INTUNE_A'),
      Author = 'nicolonsky',
      Contributor = 'julien-ly'
  )]
  [CmdletBinding()]
  [OutputType([bool])]
  param ()

  Write-Verbose 'Retrieving Intune RBAC role definitions and assignments...'
  # Help Desk Operator: 9e0cc482-82df-4ab2-a24c-0c23a3f52e1e
  $roleDefinitions = Invoke-MtGraphRequest -RelativeUri 'deviceManagement/roleDefinitions' -ApiVersion beta

  $hasAssignments = $false
  $denied = $false
  $readFailed = $false
  $notes = [System.Collections.Generic.List[string]]::new()
  $roleAssignmentsExpanded = foreach ($definition in $roleDefinitions) {
    $roleAssignments = @(Invoke-MtGraphRequest -RelativeUri "deviceManagement/roleDefinitions/$($definition.id)/roleAssignments" -ApiVersion beta)
    foreach ($assignment in $roleAssignments) {
      $hasAssignments = $true
      $assignmentDetails = Invoke-MtGraphRequest -RelativeUri "deviceManagement/roleAssignments/$($assignment.id)" -ApiVersion beta
      foreach ($memberId in $assignmentDetails.members) {
        try {
          $groupInfo = Invoke-MtGraphRequest -RelativeUri "groups/$memberId" -Select 'displayName, isManagementRestricted, isAssignableToRole, id' -ApiVersion beta -ErrorAction Stop
        } catch {
          $status = [int]$_.Exception.Response.StatusCode
          if (Test-MtGraphNotFoundError -ErrorRecord $_) {
            $notes.Add("Group $memberId was not found (HTTP 404).")
          } elseif ($status -in 401, 403) {
            $denied = $true
            $notes.Add("Graph denied access to group $memberId (HTTP $status).")
          } else {
            $readFailed = $true
            $reason = if ($status) { " (HTTP $status)" }
            $notes.Add("Could not read group $memberId$reason.")
          }
          continue
        }

        if (-not $groupInfo.id) {
          $readFailed = $true
          $notes.Add("Graph returned no group details for $memberId.")
          continue
        }
        [PSCustomObject]@{
          RoleDefinitionName     = $definition.displayName
          GroupId                = $memberId
          GroupDisplayName       = $groupInfo.displayName
          IsManagementRestricted = [bool]$groupInfo.isManagementRestricted
          IsAssignableToRole     = [bool]$groupInfo.isAssignableToRole
        }
      }
    }
  }

  # Compare the row properties so distinct groups in the same role stay in the table.
  $unprotectedGroups = @($roleAssignmentsExpanded | Where-Object { -not ($_.isManagementRestricted -or $_.isAssignableToRole) } | Select-Object -Property * -Unique)
  $uniqueNotes = @($notes | Select-Object -Unique)
  $noteText = if ($uniqueNotes.Count) { "`n`n- $($uniqueNotes -join "`n- ")" }

  # A confirmed finding takes precedence over any unreadable group, in either order.
  if ($unprotectedGroups.Count -eq 0) {
    if ($readFailed) {
      $message = $uniqueNotes -join ' '
      Add-MtTestResultDetail -Result "Error. $message"
      throw $message
    }
    if ($denied) {
      Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result "Skipped. Could not verify all assigned groups.$noteText"
      return $null
    }
    if ($notes.Count -and -not $roleAssignmentsExpanded) {
      Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'None of the groups assigned to Intune RBAC roles could be found.' -Result "Skipped. None of the assigned groups could be found.$noteText"
      return $null
    }

    $ResultDescription = if (-not $hasAssignments) {
      'Well done. No Intune RBAC role assignments were found.'
    } elseif (-not $roleAssignmentsExpanded) {
      'Well done. No groups are assigned to Intune RBAC roles.'
    } else {
      'Well done. All evaluated groups assigned to Intune RBAC roles are protected.'
    }
  } else {
    $ResultDescription = "These security groups with Intune RBAC role assignments are not protected by Restricted Management Administrative Units or Role Assignable groups:`n"
    $ResultDescription += "| RoleDefinitionName | GroupId | GroupDisplayName | IsManagementRestricted | IsAssignableToRole |`n"
    $ResultDescription += "| --- | --- | --- | --- | --- |`n"
    foreach ($group in $unprotectedGroups) {
      $ResultDescription += "| $(Get-MtSafeMarkdown $group.RoleDefinitionName) | $($group.GroupId) | $(Get-MtSafeMarkdown $group.GroupDisplayName) | $($group.IsManagementRestricted) | $($group.IsAssignableToRole) | `n"
    }
  }

  Add-MtTestResultDetail -Result ($ResultDescription + $noteText)
  return $unprotectedGroups.Count -eq 0
}
