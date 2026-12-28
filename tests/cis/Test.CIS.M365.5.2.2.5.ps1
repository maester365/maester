function Test-MtCisPhishingResistantMfaForAdmin {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy requires the phishing-resistant authentication strength for the administrative roles.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy requires the built-in Phishing-resistant MFA
        authentication strength, or a custom strength that allows only Windows Hello for Business, FIDO2 and multifactor
        certificate-based authentication, for every assigned administrator in all resources. CIS v8 covers every
        built-in role with a tenant-wide active or eligible assignment and every holder of a custom or scoped role. CIS v8
        allows documented resource exclusions, so excluded applications are listed and the result asks for investigation.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.5, L1)

    .EXAMPLE
        Test-MtCisPhishingResistantMfaForAdmin

        Returns true if an enabled policy requires phishing-resistant MFA for the administrative roles.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.5
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.5',
        Title = 'Ensure ''Phishing-resistant MFA strength'' is required for Administrators',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'privileged-access',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1111'),
        Control = ('cis-m365:5.2.2.5', 'nist-800-53-r5:IA-2(1)', 'nist-800-53-r5:IA-2(8)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    Write-Verbose 'Getting the assigned administrative roles...'
    $scope = Get-MtCisAssignedAdministratorScope
    if (@($scope.RoleIds).Count -eq 0 -and @($scope.Principals).Count -eq 0) {
        # Every tenant has at least one administrator, so an empty list means the assignments were not read; checking
        # policies against it would pass any policy.
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'No directory role assignment was read, so the administrators to cover are unknown. Check that the connection can read role management data (RoleManagement.Read.Directory).'
        return $null
    }
    $phishingResistantMethods = @('windowsHelloForBusiness', 'fido2', 'x509CertificateMultiFactor')
    $phishingResistantStrengthId = '00000000-0000-0000-0000-000000000004'

    $candidates = @($policies | Where-Object { $_.grantControls.authenticationStrength.id -and (@($_.conditions.signInRiskLevels | Where-Object { $_ }).Count -eq 0 -and @($_.conditions.userRiskLevels | Where-Object { $_ }).Count -eq 0) })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AssignedAdministratorRoles)
        $coverage = Get-MtCisAdministratorRoleCoverage -Policy $policy -Scope $scope
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $strength = $policy.grantControls.authenticationStrength
        $allowed = @($strength.allowedCombinations)
        $otherMethods = @($allowed | Where-Object { $phishingResistantMethods -notcontains $_ })
        $strengthOk = $strength.id -eq $phishingResistantStrengthId -or ($strength.policyType -eq 'custom' -and $allowed.Count -gt 0 -and $otherMethods.Count -eq 0)
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Covers every assigned administrator' = $coverage.Problems.Count -eq 0
            'Phishing-resistant strength only' = [bool]$strengthOk
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($coverage.Problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        [pscustomobject]@{
            Name                 = $policy.displayName
            State                = $policy.state
            ExcludedApplications = @(Get-MtCisConditionalAccessExcludedApplication -Policy $policy)
            Unverified           = @($coverage.Unverified)
            UserExclusions       = Get-MtCisConditionalAccessUserExclusion -Policy $policy
            Failed               = $failedText
            Pass                 = $failed.Count -eq 0
        }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # CIS v8 allows documented resource exclusions; Maester cannot see whether they are documented. A role holder that
    # is not listed by ID may be a member of an included group whose members could not be read.
    $investigate = $testResult -and @($passing | Where-Object { $_.ExcludedApplications.Count -eq 0 -and $_.Unverified.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy requires phishing-resistant MFA for every assigned administrator.'
    $investigateText = 'An enabled Conditional Access policy requires phishing-resistant MFA for the assigned administrators, but it excludes applications or some role holders could not be confirmed. CIS allows documented resource exclusions: confirm each one is documented and reviewed.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that uses an authentication strength was found.' } else { 'No enabled Conditional Access policy requires phishing-resistant MFA for every assigned administrator.' }

    $resultMd = "| Policy | State | Excluded applications | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $excludedApplications = if ($row.ExcludedApplications.Count -gt 0) { $row.ExcludedApplications -join ', ' } else { 'None' }
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.ExcludedApplications.Count -gt 0 -or $row.Unverified.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        if ($row.Unverified.Count -gt 0) { $result += " (not confirmed: $($row.Unverified -join ', '))" }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $excludedApplications | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }
    if (-not $scope.EligibleChecked) {
        $resultMd += "`nEligible (PIM) role assignments were not read, because the tenant has no Microsoft Entra ID P2 or Governance licence. Only active assignments are checked.`n"
    }

    if ($investigate) {
        $testResultMarkdown = "$investigateText`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. $passText`n`n%TestResult%"
    } else {
        $testResultMarkdown = "$failText`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
