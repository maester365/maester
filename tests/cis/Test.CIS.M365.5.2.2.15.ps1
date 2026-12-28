function Test-MtCisGeographicAccessControl {
    <#
    .SYNOPSIS
        Checks that a Conditional Access policy blocks sign-ins from untrusted locations.

    .DESCRIPTION
        Checks that at least one enabled Conditional Access policy blocks access for all users and all resources with no
        application exclusions, includes either all locations or only untrusted named locations (countries, or IP ranges
        not marked trusted), and excludes the locations that stay permitted: AllTrusted, a trusted IP location, or another
        named location. Excluding a country or an untrusted IP location is an organisational decision, so a policy that
        relies on one is reported for investigation.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.2.2.15, L2)

    .EXAMPLE
        Test-MtCisGeographicAccessControl

        Returns true if an enabled policy blocks sign-ins from outside the trusted locations.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.2.2.15
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.2.2.15',
        Title = 'Ensure exclusionary geographic access controls are utilized',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1078.004',
        Control = ('cis-m365:5.2.2.15', 'nist-800-53-r5:AC-3'),
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Conditional Access policies...'
    $policies = Get-MtConditionalAccessPolicy
    Write-Verbose 'Getting named locations...'
    $locations = Invoke-MtGraphRequest -RelativeUri 'identity/conditionalAccess/namedLocations'
    # Country locations and IP locations that are not marked trusted can be blocked.
    $untrustedIds = @($locations | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.countryNamedLocation' -or ($_.'@odata.type' -eq '#microsoft.graph.ipNamedLocation' -and $_.isTrusted -ne $true) } | ForEach-Object { $_.id })
    $trustedIds = @(Get-MtTrustedNamedLocationId) + 'AllTrusted'
    $locationNames = @{}
    foreach ($location in @($locations)) { if ($location.id -and $location.displayName) { $locationNames[[string]$location.id] = [string]$location.displayName } }

    # Policies with a location condition. A missing condition is null, which @() would count as one item.
    $candidates = @($policies | Where-Object { @($_.conditions.locations.excludeLocations | Where-Object { $_ }).Count -gt 0 -or @($_.conditions.locations.includeLocations | Where-Object { $_ }).Count -gt 0 })

    $report = foreach ($policy in $candidates) {
        $problems = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AllUsers -TargetedCondition Locations -ApplicationExclusion Fail)
        $grantProblems = @(Get-MtCisConditionalAccessGrantProblem -Policy $policy)
        $includeLocations = @($policy.conditions.locations.includeLocations | Where-Object { $_ })
        $excludeLocations = @($policy.conditions.locations.excludeLocations | Where-Object { $_ })
        # All locations, or only locations that can be blocked. AllTrusted or a trusted IP location in the include fails.
        $includeOk = $includeLocations -contains 'All' -or ($includeLocations.Count -gt 0 -and @($includeLocations | Where-Object { $untrustedIds -notcontains $_ }).Count -eq 0)
        # The permitted locations: trusted ones, or (an organisational decision) countries and untrusted IP locations.
        $otherExclusions = @($excludeLocations | Where-Object { $trustedIds -notcontains $_ })
        $checks = [ordered]@{
            'Scope covers the required users and apps' = $problems.Count -eq 0
            'Location condition covers the required locations' = $includeOk -and $excludeLocations.Count -gt 0
            'Block access' = @($policy.grantControls.builtInControls) -contains 'block'
            'Grant controls combine as required' = $grantProblems.Count -eq 0
            'Enabled' = $policy.state -eq 'enabled'
        }
        $failed = @($checks.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key })
        $details = @($problems) + @($grantProblems)
        $failedText = $failed -join ', '
        if ($details.Count -gt 0) { $failedText += " ($($details -join '; '))" }
        [pscustomobject]@{
            Name             = $policy.displayName
            State            = $policy.state
            Failed           = $failedText
            Pass             = $failed.Count -eq 0
            OtherExclusions  = $otherExclusions
            UserExclusions   = Get-MtCisConditionalAccessUserExclusion -Policy $policy
        }
    }
    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # A passing policy that permits only trusted locations needs no review. One that permits a country or an untrusted
    # IP location does: CIS calls those exclusions an organisational decision.
    $investigate = $testResult -and @($passing | Where-Object { $_.OtherExclusions.Count -eq 0 }).Count -eq 0
    $passText = 'An enabled Conditional Access policy blocks sign-ins from outside the permitted locations.'
    $investigateText = 'An enabled Conditional Access policy blocks sign-ins from outside the permitted locations, but it permits a country or an untrusted IP location. Confirm that these exclusions are documented and still needed.'
    $failText = if ($candidates.Count -eq 0) { 'No Conditional Access policy that uses a location condition was found.' } else { 'No enabled Conditional Access policy blocks sign-ins from outside the permitted locations.' }

    $resultMd = "| Policy | State | Permitted countries or untrusted locations | Excluded users and groups | Failed checks | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $other = if ($row.OtherExclusions.Count -gt 0) {
            @($row.OtherExclusions | ForEach-Object { if ($locationNames.ContainsKey([string]$_)) { Get-MtSafeMarkdown $locationNames[[string]$_] } else { $_ } }) -join ', '
        } else { 'None' }
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.OtherExclusions.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.State) | $other | $($row.UserExclusions) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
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
