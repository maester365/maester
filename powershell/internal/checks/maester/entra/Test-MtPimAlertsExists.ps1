function Test-MtPimAlertsExists {
    <#
    .Synopsis
    Checks if PIM alerts exists

    .Description
    GET `/beta/identityGovernance/roleManagementAlerts/alerts/{unifiedRoleManagementAlertId}`

    .Example
    Test-MtPimAlertsExists -FilteredAccessLevel "ControlPlane" -AlertId "RolesAssignedOutsidePimAlert"

    .LINK
    https://maester.dev/docs/commands/Test-MtPimAlertsExists
    #>
  [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Exists is not a plurality')]
  [OutputType([object])]
  [CmdletBinding()]

  param (
    [Parameter(Mandatory = $true, ValueFromPipeline = $true, Position = 0)]
    [ValidateSet('RedundantAssignmentAlert', 'RolesAssignedOutsidePimAlert', 'SequentialActivationRenewalsAlert', 'TooManyGlobalAdminsAssignedToTenantAlert', 'StaleSignInAlert')]
    # ID for the alert to test.
    [string]$AlertId,

    [Parameter(ValueFromPipelineByPropertyName = $true, Position = 1)]
    [ValidateSet('ControlPlane', 'ManagementPlane')]
    # Filter based on Enterprise Access Model Tiering. Can be 'ControlPlane' and/or 'ManagementPlane'.
    [string[]]$FilteredAccessLevel = $null,

    [Parameter(ValueFromPipelineByPropertyName = $true, Position = 2)]
    # Break glass accounts and groups to exclude: the entries of the EmergencyAccessAccounts setting.
    [object[]]$EmergencyAccessAccounts = @()
  )

  begin {
    $mgContext = Get-MgContext
    $tenantId = $mgContext.TenantId

    $EamClassification = $null
  }

  process {

    try {
      # Get the PIM v3 alert and its related definition, configuration, and incidents.
      Write-Verbose 'Getting PIM Alerts'
      $AlertResourceId = "DirectoryRole_$($tenantId)_$AlertId"
      $Alert = Invoke-MtGraphRequest -ApiVersion 'beta' -RelativeUri "identityGovernance/roleManagementAlerts/alerts/$($AlertResourceId)?`$expand=alertDefinition,alertConfiguration,alertIncidents"
      # Keep per-call compatibility properties and filtered counts out of the Graph cache.
      $Alert = $Alert.PSObject.Copy()
      $AlertDefinition = $Alert.alertDefinition

      # PIM reports an alert it has never scanned as inactive, which would read as a pass.
      $lastScanned = $Alert.lastScannedDateTime
      $lastScanUtc = $null
      if ($lastScanned -is [datetimeoffset]) {
        $lastScanUtc = $lastScanned.UtcDateTime
      } elseif ($lastScanned -is [datetime]) {
        $lastScanUtc = $lastScanned.ToUniversalTime()
      } elseif (-not [string]::IsNullOrWhiteSpace("$lastScanned")) {
        $parsedScan = [datetimeoffset]::MinValue
        if ([datetimeoffset]::TryParse("$lastScanned", [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsedScan)) {
          $lastScanUtc = $parsedScan.UtcDateTime
        }
      }
      if (-not $Alert.isActive -and $null -ne $lastScanUtc -and $lastScanUtc.Year -le 1) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'PIM has not scanned this alert in the tenant yet, so there is no result to evaluate. Refresh the PIM alerts for Microsoft Entra roles (POST /beta/identityGovernance/roleManagementAlerts/alerts/refresh), then run Maester again.'
        return $null
      }

      $AffectedRoleAssignments = if ($Alert.isActive) { @($Alert.alertIncidents) } else { @() }

      # Preserve the PIM v2 result properties consumed by the Maester tests and cmdlet callers.
      @{
        alertName        = $AlertDefinition.displayName
        alertDescription = $AlertDefinition.description
        securityImpact   = $AlertDefinition.securityImpact
        mitigationSteps  = $AlertDefinition.mitigationSteps
        howToPrevent     = $AlertDefinition.howToPrevent
      }.GetEnumerator() | ForEach-Object {
        $Alert | Add-Member -MemberType NoteProperty -Name $_.Key -Value $_.Value -Force
      }

      # Filtering based on (EntraOps) Enterprise Access Model Tiering
      if ($null -ne $FilteredAccessLevel) {
        if ($null -eq $EamClassification) {
          $EamClassification = Get-MtEamClassification
        }
        if ($null -eq $EamClassification -or $EamClassification.Count -eq 0) {
          throw 'The EAM classification table is empty.'
        }
        # Derive each item's tier filter after pipeline property binding.
        $FilteredClassification = @(
          $EamClassification.GetEnumerator() |
            Where-Object { $_.Value -in $FilteredAccessLevel } |
            ForEach-Object Key
        )
        Write-Verbose 'Filtering based on Enterprise Access Model Tiering'
        $AffectedRoleAssignments = $AffectedRoleAssignments | Where-Object { $_.RoleTemplateId -in $FilteredClassification }
      }

      # Exclude Break Glass from Alerts
      if (@($AffectedRoleAssignments).Count -gt 0) {
        # A group entry excludes the group itself and everyone in it.
        $breakGlassIds = @(
          foreach ($account in Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts) {
            $account.ObjectId
            if ($account.Type -eq 'group') { (Get-MtGroupMember -GroupId $account.ObjectId -Recursive).id }
          }
        ) | Where-Object { $_ }
        $AffectedRoleAssignments | Where-Object { $_.AssigneeId -in $breakGlassIds } | ForEach-Object {
          Write-Verbose "$($_.AssigneeUserPrincipalName) has been defined as Break Glass and removed from $($Alert.id)"
        }
        $AffectedRoleAssignments = $AffectedRoleAssignments | Where-Object { $_.AssigneeId -notin $breakGlassIds }
      }

      # Set number of affected Items to value of filtered items (for example, original alert has two affected items, but all of them are break glass and excluded from the test)
      $Alert | Add-Member -MemberType NoteProperty -Name numberOfAffectedItems -Value @($AffectedRoleAssignments).Count -Force

      # Create test result and details
      $convertHtmlLinkToMD = '<a.*?href=["'']([^"'']*)["''][^>]*>([^<]*)<\/a>' # Regular expression to detect HTML links
      $testDescription = "

**Security Impact**`n`n
$($Alert.securityImpact -replace $convertHtmlLinkToMD, '[$2]($1)')

**Mitigation steps**`n`n
$($Alert.mitigationSteps -replace $convertHtmlLinkToMD, '[$2]($1)')

**How to prevent**`n`n
$($Alert.howToPrevent -replace $convertHtmlLinkToMD, '[$2]($1)')
"

      $AffectedRoleAssignmentSummary = @()
      $AffectedRoleAssignmentSummary += foreach ($AffectedRoleAssignment in $AffectedRoleAssignments) {
        if ($null -ne $AffectedRoleAssignment.AssigneeDisplayName -or $null -ne $AffectedRoleAssignment.RoleDisplayName) {
          "  -  $($AffectedRoleAssignment.AssigneeDisplayName) with $($AffectedRoleAssignment.RoleDisplayName) by AssigneeId $($AffectedRoleAssignment.AssigneeId)`n"
        } else {
          "  -  $($AffectedRoleAssignment.AssigneeName) ($($AffectedRoleAssignment.AssigneeUserPrincipalName))`n"
        }
      }

      if ($null -ne $Alert -and @($AffectedRoleAssignments).Count -gt 0) {
        $testResult = "$($Alert.alertDescription)`n`n
$($AffectedRoleAssignmentSummary)
Get more details from the PIM alert [$(Get-MtSafeMarkdown $Alert.alertName)](https://portal.azure.com/#view/Microsoft_Azure_PIMCommon/AlertDetail/providerId/aadroles/alertId/$($AlertId)/resourceId/$($tenantId)) in the Azure Portal.
"
      } else {
        $lastScanText = if ($null -ne $lastScanUtc) { " (last scan: $($lastScanUtc.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC)" } else { '' }
        $testResult = "Well done. No role assignment in scope is affected by the PIM alert **$(Get-MtSafeMarkdown $Alert.alertName)**$lastScanText."
      }

      Add-MtTestResultDetail -Description $testDescription -Result $testResult
      return $Alert
    } catch {
      Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
      return $null
    }
  } # end process block
} # end function
