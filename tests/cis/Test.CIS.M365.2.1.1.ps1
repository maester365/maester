function Test-MtCisSafeLink {
    <#
    .SYNOPSIS
    Checks if safe links for office applications are Enabled

    .DESCRIPTION
    Safe Links should protect email, Teams and Office apps. CIS v8 accepts any policy that is turned on and broadly
    scoped: the Standard or Strict preset security policy (Microsoft sets their Safe Links settings), or a custom
    Safe Links policy that meets every recommended setting. The Built-in protection preset does not meet it. A
    qualifying policy whose only condition is a list of every accepted domain applies to all recipients; one that is
    scoped to other recipients or has exceptions is reported for investigation.
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (2.1.1, L2)

    .EXAMPLE
    Test-MtCisSafeLink

    Returns true if a turned-on preset or custom Safe Links policy meets the CIS settings.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisSafeLink
    #>
    [MaesterTest(
        Id = 'CIS.M365.2.1.1',
        Title = 'Ensure Safe Links for Office Applications is Enabled',
        Product = 'defender',
        RelatedProduct = 'exchange',
        Feature = 'safe-links',
        Area = 'email-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1566.002', 'T1204.001'),
        Control = ('cis-m365:2.1.1', 'nist-800-53-r5:SI-3'),
        Service = ('ExchangeOnline', 'Graph'),
        License = 'ATP_ENTERPRISE',
        Author = 'NZLostboy',
        Contributor = 'Mynster9361'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Safe Links rules and policies...'
    $presetRules = @(Get-MtExo -Request ATPProtectionPolicyRule | Where-Object { $_.Identity -in 'Strict Preset Security Policy', 'Standard Preset Security Policy' })
    $customRules = @(Get-MtExo -Request SafeLinksRule)
    $policies = @(Get-MtExo -Request SafeLinksPolicy)

    # The settings CIS asks for in a custom policy. Microsoft sets them in the Standard and Strict presets.
    $requiredSettings = [ordered]@{
        EnableSafeLinksForEmail  = $true
        EnableSafeLinksForTeams  = $true
        EnableSafeLinksForOffice = $true
        TrackClicks              = $true
        AllowClickThrough        = $false
        ScanUrls                 = $true
        EnableForInternalSenders = $true
        DeliverMessageAfterScan  = $true
        DisableUrlRewrite        = $false
    }

    # A rule applies to all recipients when it names no recipients, groups or domains and has no exceptions, or when
    # its only condition is a list of domains that holds every accepted domain (a custom rule must name recipients).
    $acceptedDomains = @()
    if (@(@($presetRules) + @($customRules) | Where-Object { @($_.RecipientDomainIs | Where-Object { $_ }).Count -gt 0 }).Count -gt 0) {
        # Coexistence domains of a hybrid tenant receive no mail of their own.
        $acceptedDomains = @(Get-MtExo -Request AcceptedDomain | Where-Object { $_.IsCoExistenceDomain -ne $true } |
                ForEach-Object { if ($_.DomainName) { [string]$_.DomainName } else { [string]$_.Name } } | Where-Object { $_ })
    }
    $getScope = {
        param($Rule)
        $limits = @('SentTo', 'SentToMemberOf', 'RecipientDomainIs', 'ExceptIfSentTo', 'ExceptIfSentToMemberOf', 'ExceptIfRecipientDomainIs') |
            Where-Object { @($Rule.$_ | Where-Object { $_ }).Count -gt 0 }
        if (@($limits).Count -eq 0) { return 'All recipients' }
        $ruleDomains = @($Rule.RecipientDomainIs | Where-Object { $_ } | ForEach-Object { [string]$_ })
        if ((@($limits) -join ',') -eq 'RecipientDomainIs' -and $acceptedDomains.Count -gt 0 -and
            @($acceptedDomains | Where-Object { $_ -notin $ruleDomains }).Count -eq 0) {
            return 'All recipients (every accepted domain)'
        }
        "Limited by $(@($limits) -join ', ')"
    }

    $report = [System.Collections.Generic.List[object]]::new()
    foreach ($rule in $presetRules) {
        $enabled = $rule.State -eq 'Enabled'
        $report.Add([pscustomobject]@{
                Name   = $rule.Identity
                Type   = 'Preset'
                State  = $rule.State
                Scope  = & $getScope $rule
                Failed = if ($enabled) { '' } else { 'The preset is turned off' }
                Pass   = $enabled
            })
    }
    foreach ($rule in @($customRules | Sort-Object { [int]$_.Priority })) {
        $policy = @($policies | Where-Object { $_.Name -eq $rule.SafeLinksPolicy -or $_.Identity -eq $rule.SafeLinksPolicy }) | Select-Object -First 1
        $failedSettings = @(foreach ($setting in $requiredSettings.GetEnumerator()) {
                if ($null -eq $policy -or $policy.($setting.Key) -ne $setting.Value) { $setting.Key }
            })
        $failed = @()
        if ($rule.State -ne 'Enabled') { $failed += 'The rule is turned off' }
        if ($null -eq $policy) { $failed += "Policy $($rule.SafeLinksPolicy) was not found" } elseif ($failedSettings.Count -gt 0) { $failed += $failedSettings }
        $report.Add([pscustomobject]@{
                Name   = "$($rule.Name) (priority $($rule.Priority))"
                Type   = 'Custom'
                State  = $rule.State
                Scope  = & $getScope $rule
                Failed = $failed -join ', '
                Pass   = $failed.Count -eq 0
            })
    }

    $passing = @($report | Where-Object { $_.Pass })
    $testResult = $passing.Count -gt 0
    # CIS asks for a broadly scoped policy, which is a judgement when a qualifying policy names recipients.
    $investigate = $testResult -and @($passing | Where-Object { $_.Scope -like 'All recipients*' }).Count -eq 0

    $portalLink = 'https://security.microsoft.com/presetSecurityPolicies'
    if ($investigate) {
        $testResultMarkdown = "A turned-on Safe Links policy meets the CIS settings, but it applies only to some recipients or has exceptions. Confirm that it covers the whole organisation ($portalLink).`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "Well done. A turned-on Safe Links policy that applies to all recipients meets the CIS settings ($portalLink).`n`n%TestResult%"
    } elseif ($report.Count -eq 0) {
        $testResultMarkdown = "No Standard or Strict preset and no custom Safe Links rule was found. The Built-in protection preset does not meet CIS ($portalLink).`n`n%TestResult%"
    } else {
        $testResultMarkdown = "No turned-on preset or custom Safe Links policy meets the CIS settings ($portalLink).`n`n%TestResult%"
    }

    $resultMd = "| Policy | Type | State | Scope | Failed settings | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $result = if (-not $row.Pass) { '❌ Fail' } elseif ($row.Scope -notlike 'All recipients*') { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $(Get-MtSafeMarkdown $row.Name) | $($row.Type) | $($row.State) | $(Get-MtSafeMarkdown $row.Scope) | $(if ($row.Failed) { $row.Failed } else { 'None' }) | $result |`n"
    }

    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
