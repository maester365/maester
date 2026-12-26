function Test-MtCisStrictPresetForPriorityAccount {
    <#
    .SYNOPSIS
        Checks that the Strict preset security policy protects the priority accounts.

    .DESCRIPTION
        Checks that the Exchange Online Protection and Defender for Office 365 rules of the Strict preset security policy
        are enabled and apply to every priority account (a rule with no recipient conditions applies to all recipients),
        that no priority account is excluded, and that the Strict anti-phishing policy protects every priority account
        from impersonation. Group conditions and trusted senders and domains need a review and give Investigate.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (2.4.2, L1)

    .EXAMPLE
        Test-MtCisStrictPresetForPriorityAccount

        Returns true if the Strict preset security policy protects every priority account.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.2.4.2
    #>
    [MaesterTest(
        Id = 'CIS.M365.2.4.2',
        Title = 'Ensure Priority accounts have ''Strict protection'' presets applied',
        Product = 'defender',
        Feature = 'tenant-settings',
        Area = 'email-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1566',
        Control = ('cis-m365:2.4.2', 'nist-800-53-r5:SI-4(5)'),
        Service = 'ExchangeOnline',
        License = 'ATP_ENTERPRISE',
        Author = 'JeremyFinney-lgtm',
        Contributor = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting Strict preset security policy rules and priority accounts...'
    $eopRule = @(Get-MtExo -Request EOPProtectionPolicyRule) | Where-Object { $_.Identity -eq 'Strict Preset Security Policy' } | Select-Object -First 1
    $atpRule = @(Get-MtExo -Request ATPProtectionPolicyRule) | Where-Object { $_.Identity -eq 'Strict Preset Security Policy' } | Select-Object -First 1
    $antiPhish = @(Get-MtExo -Request AntiPhishPolicy) | Where-Object { $_.RecommendedPolicyType -eq 'Strict' } | Select-Object -First 1
    $vipUsers = @(Get-MtExo -Request VipUser)

    # The names a rule can use for a priority account, and the domain of its address.
    $accounts = foreach ($vip in $vipUsers) {
        $address = [string]$(if ($vip.WindowsEmailAddress) { $vip.WindowsEmailAddress } else { $vip.UserPrincipalName })
        [pscustomobject]@{
            Label  = if ($vip.DisplayName) { [string]$vip.DisplayName } else { $address }
            Names  = @($vip.UserPrincipalName, $vip.WindowsEmailAddress, $vip.Name, $vip.Identity, $vip.Alias) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() }
            Domain = if ($address -match '@(.+)$') { $Matches[1].ToLowerInvariant() } else { $null }
        }
    }
    $lower = { param($values) @($values | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() }) }

    $report = foreach ($entry in @(
            [pscustomobject]@{ Name = 'Exchange Online Protection'; Rule = $eopRule }
            [pscustomobject]@{ Name = 'Defender for Office 365'; Rule = $atpRule })) {
        $rule = $entry.Rule
        $failed = @()
        $review = @()
        if (-not $rule) {
            $failed += 'Rule not found'
        } else {
            if ($rule.State -ne 'Enabled') { $failed += 'Rule is not enabled' }
            $sentTo = & $lower $rule.SentTo
            $domains = & $lower $rule.RecipientDomainIs
            $groups = @($rule.SentToMemberOf | Where-Object { $_ })
            $exceptTo = & $lower $rule.ExceptIfSentTo
            $exceptDomains = & $lower $rule.ExceptIfRecipientDomainIs
            $exceptGroups = @($rule.ExceptIfSentToMemberOf | Where-Object { $_ })
            foreach ($account in $accounts) {
                # Condition types combine with AND; a rule with no condition applies to all recipients.
                $included = 'Yes'
                if ($sentTo.Count -gt 0 -and -not @($account.Names | Where-Object { $_ -in $sentTo }).Count) { $included = 'No' }
                if ($domains.Count -gt 0 -and $account.Domain -notin $domains) { $included = 'No' }
                if ($included -eq 'Yes' -and $groups.Count -gt 0) { $included = 'Unknown' }
                if (@($account.Names | Where-Object { $_ -in $exceptTo }).Count -or ($account.Domain -and $account.Domain -in $exceptDomains)) { $included = 'No' }
                if ($included -eq 'Yes' -and $exceptGroups.Count -gt 0) { $included = 'Unknown' }
                if ($included -eq 'No') { $failed += "$($account.Label) not covered" }
                elseif ($included -eq 'Unknown') { $review += "$($account.Label) (group condition)" }
            }
        }
        $scope = if (-not $rule) { 'None' }
        elseif (-not (@($rule.SentTo) + @($rule.SentToMemberOf) + @($rule.RecipientDomainIs) | Where-Object { $_ })) { 'All recipients' }
        else { 'Specific recipients' }
        if ($rule -and @(@($rule.ExceptIfSentTo) + @($rule.ExceptIfSentToMemberOf) + @($rule.ExceptIfRecipientDomainIs) | Where-Object { $_ })) { $scope += ' with exceptions' }
        [pscustomobject]@{ Component = $entry.Name; State = $(if ($rule) { $rule.State } else { 'Not found' }); Scope = $scope; Failed = $failed; Review = $review }
    }

    # Impersonation protection of the Strict anti-phishing policy: entries are 'Display name;address'.
    # Exchange ignores the list while EnableTargetedUserProtection is off.
    $protectionOn = $antiPhish.EnableTargetedUserProtection -eq $true
    $protected = & $lower @($antiPhish.TargetedUsersToProtect | ForEach-Object { ([string]$_ -split ';')[-1].Trim() })
    $notProtected = @($accounts | Where-Object { -not @($_.Names | Where-Object { $_ -in $protected }).Count } | ForEach-Object { $_.Label })
    $trusted = @(@($antiPhish.ExcludedSenders) + @($antiPhish.ExcludedDomains) | Where-Object { $_ })
    $phishFailed = @()
    if (-not $antiPhish) { $phishFailed += 'Strict anti-phishing policy not found' }
    elseif (-not $protectionOn -and $accounts) { $phishFailed += 'User impersonation protection is off (EnableTargetedUserProtection), so the protected custom users are ignored' }
    elseif ($notProtected.Count -gt 0) { $phishFailed += "Not in protected custom users: $($notProtected -join ', ')" }
    $report += [pscustomobject]@{
        Component = 'Strict anti-phishing policy'
        State     = $(if ($antiPhish) { 'Found' } else { 'Not found' })
        Scope     = $(if ($antiPhish -and -not $protectionOn) { 'User impersonation protection off' } else { "$($protected.Count) protected custom user(s)" })
        Failed    = $phishFailed
        Review    = @(if ($trusted.Count -gt 0) { "Trusted senders and domains: $($trusted -join ', ')" })
    }

    $testResult = @($report | Where-Object { $_.Failed.Count -gt 0 }).Count -eq 0
    $investigate = $testResult -and ($vipUsers.Count -eq 0 -or @($report | Where-Object { $_.Review.Count -gt 0 }).Count -gt 0)

    $resultMd = "| Component | State | Scope | Finding | Result |`n"
    $resultMd += "| --- | --- | --- | --- | --- |`n"
    foreach ($row in $report) {
        $finding = @($row.Failed) + @($row.Review)
        $result = if ($row.Failed.Count -gt 0) { '❌ Fail' } elseif ($row.Review.Count -gt 0) { '🔍 Investigate' } else { '✅ Pass' }
        $resultMd += "| $($row.Component) | $($row.State) | $($row.Scope) | $(if ($finding) { Get-MtSafeMarkdown -Text ($finding -join '; ') } else { 'None' }) | $result |`n"
    }
    $resultMd += "`nPriority accounts: $($vipUsers.Count)`n"

    if (-not $testResult -and $vipUsers.Count -eq 0) {
        $testResultMarkdown = "The Strict preset security policy is not set up as CIS requires (see the findings below), and no priority accounts are tagged, so the test could not check which accounts it protects. Tag them as priority accounts (CIS 2.4.1).`n`n%TestResult%"
    } elseif (-not $testResult) {
        $testResultMarkdown = "The Strict preset security policy does not protect every priority account.`n`n%TestResult%"
    } elseif ($vipUsers.Count -eq 0) {
        $testResultMarkdown = "The Strict preset security policy rules are enabled, but no priority accounts are tagged, so the test could not confirm that they are protected. Tag them as priority accounts (CIS 2.4.1).`n`n%TestResult%"
    } elseif ($investigate) {
        $testResultMarkdown = "The Strict preset security policy protects the priority accounts it can confirm. Review the group conditions and trusted senders and domains below.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Well done. The Strict preset security policy protects every priority account.`n`n%TestResult%"
    }
    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$investigate
    return $testResult
}
