function Test-MtAppManagementPolicyEnabled {
    <#
    .Synopsis
    Checks if the default app management policy is enabled with a password or certificate restriction.

    .Description
    GET /policies/defaultAppManagementPolicy

    .Example
    Test-MtAppManagementPolicyEnabled

    .LINK
    https://maester.dev/docs/commands/Test-MtAppManagementPolicyEnabled
    #>
  [MaesterTest(
      Id = 'MT.1002',
      Title = 'App management restrictions on applications and service principals is configured and enabled.',
      Product = 'entra',
      Feature = 'applications',
      Area = 'applications',
      ResourceType = 'Tenant',
      Severity = 'Medium',
      UserImpact = 'Low',
      ImplementationCost = 'Medium',
      Mitre = ('T1078.004', 'T1098.001', 'T1552'),
      Service = 'Graph',
      Author = 'f-bader',
      Contributor = ('merill', 'BakkerJan')
  )]
  [CmdletBinding()]
  [OutputType([bool])]
  param()

  $defaultAppManagementPolicy = Invoke-MtGraphRequest -RelativeUri 'policies/defaultAppManagementPolicy'
  Write-Verbose -Message "Default App Management Policy: $($defaultAppManagementPolicy.isEnabled)"
  $isEnabled = $defaultAppManagementPolicy.isEnabled -eq 'True'
  # Only password and certificate restrictions count. Microsoft may turn on others by itself, such as identifier URI restrictions.
  $restrictions = foreach ($scope in $defaultAppManagementPolicy.applicationRestrictions, $defaultAppManagementPolicy.servicePrincipalRestrictions) { $scope.passwordCredentials; $scope.keyCredentials }
  $result = $isEnabled -and [bool]($restrictions | Where-Object { $_.state -eq 'enabled' })

  if ($result) {
    $resultMarkdown = 'Well done. Your tenant has an app management policy enabled with password or certificate restrictions.'
  } elseif ($isEnabled) {
    $resultMarkdown = 'Your tenant has an app management policy enabled, but no password or certificate restriction (`passwordCredentials` or `keyCredentials`) in it is enabled.'
  } else {
    $resultMarkdown = 'Your tenant does not have an app management policy enabled.'
  }

  Add-MtTestResultDetail -Result $resultMarkdown
  return $result
}
