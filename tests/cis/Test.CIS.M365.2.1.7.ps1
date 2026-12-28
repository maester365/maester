function Test-MtCisSafeAntiPhishingPolicy {
    <#
    .SYNOPSIS
    Checks if the anti-phishing policy matches CIS recommendations

    .DESCRIPTION
    Evaluates anti-phishing policies and their highest-priority enabled matching rules. It checks enabled status, phishing threshold, targeted user and organization domain protection, mailbox intelligence and spoof protection, quarantine actions, safety tips, DMARC handling, and recipient scope. The test passes when at least one returned policy meets all checked criteria; it does not require every returned policy to pass.
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (2.1.7, L2)

    .EXAMPLE
    Test-MtCisSafeAntiPhishingPolicy

    Returns true if at least one anti-phishing policy and its highest-priority enabled matching rule meet all CIS checks. Recipient scope passes with no targets, or with every accepted domain and no group or user targets; exclusions are not validated. When no policy passes and a policy fails only on its rule scope, the result is Investigate if the rule targets groups and no users, since the check does not read group membership, or if it adds users to every accepted domain or to a group: the scope then depends on whether the rule matches all or any of its conditions, which the rule does not show (MC1546447). A group rule that also lists only some accepted domains covers only the group members in those domains when it matches all conditions. Users alone, or users with only some accepted domains, fail.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisSafeAntiPhishingPolicy
    #>
    [MaesterTest(
        Id = 'CIS.M365.2.1.7',
        Title = 'Ensure that an anti-phishing policy has been created',
        Product = 'defender',
        RelatedProduct = 'exchange',
        Feature = 'anti-phishing',
        Area = 'email-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1566', 'T1684.001', 'T1684.002'),
        Control = ('cis-m365:2.1.7', 'nist-800-53-r5:SI-8'),
        Service = ('ExchangeOnline', 'Graph'),
        License = 'ATP_ENTERPRISE',
        Author = 'NZLostboy',
        Contributor = ('thomas-s-schmidt', 'Mynster9361', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting anti-phishing policies and rules...'
    $policies = @(Get-MtExo -Request AntiPhishPolicy)
    $rules = @(Get-MtExo -Request AntiPhishRule)
    # Preset security policies are scoped by the EOP protection policy rules, not by the custom anti-phishing rules.
    $presetRules = @(Get-MtExo -Request EOPProtectionPolicyRule | Where-Object { $_.State -eq 'Enabled' })
    if ($policies.Count -eq 0) {
        Add-MtTestResultDetail -Result 'No anti-phishing policies were returned; compliance could not be established.'
        return $false
    }

    $acceptedDomains = @(Get-MtExo -Request AcceptedDomain | ForEach-Object { $_.Name })
    $policyReports = foreach ($policy in $policies) {
        $policyNames = @($policy.Name, $policy.Identity) | Where-Object { $_ }
        $matchingRules = @($rules | Where-Object { $_.AntiPhishPolicy -in $policyNames })
        $enabledRules = @($matchingRules | Where-Object { $_.State -eq 'Enabled' } | Sort-Object { [int]$_.Priority })
        $rule = if ($enabledRules.Count -gt 0) { $enabledRules[0] } else { $null }
        if ($policy.RecommendedPolicyType -in 'Strict', 'Standard') {
            $rule = $presetRules | Where-Object { $_.Identity -eq "$($policy.RecommendedPolicyType) Preset Security Policy" } | Select-Object -First 1
        }

        $domainTargets = @($rule.RecipientDomainIs | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $groupTargets = @($rule.SentToMemberOf | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $userTargets = @($rule.SentTo | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $recipientConditions = @($domainTargets + $groupTargets + $userTargets)
        $domainScopeCoversTenant = $domainTargets.Count -gt 0 -and $acceptedDomains.Count -gt 0 -and @($acceptedDomains | Where-Object { $_ -notin $domainTargets }).Count -eq 0
        # Users, groups and domains are different condition types. A rule that matches all of them (AND, the logic of existing
        # rules) applies only to the listed users. Rules created or edited after the MC1546447 rollout match any of them (OR),
        # and the rule does not expose which logic applies, so users added to domain or group targets need investigation.
        $scopeDependsOnMatchLogic = $null -ne $rule -and $userTargets.Count -gt 0 -and ($domainScopeCoversTenant -or $groupTargets.Count -gt 0)
        # A rule that targets groups and no users covers whoever is in the groups, and the check does not read group membership.
        $scopeDependsOnGroupMembership = $null -ne $rule -and $groupTargets.Count -gt 0 -and $userTargets.Count -eq 0
        # With only some accepted domains as well, a rule that matches all conditions covers only the group members in those domains.
        $groupScopeLimitedByDomains = $scopeDependsOnGroupMembership -and $domainTargets.Count -gt 0 -and -not $domainScopeCoversTenant
        $scopePass = $null -ne $rule -and ($recipientConditions.Count -eq 0 -or ($domainScopeCoversTenant -and $groupTargets.Count -eq 0 -and $userTargets.Count -eq 0))
        $scopeDescription = if ($null -eq $rule) {
            'No enabled matching rule'
        } elseif ($recipientConditions.Count -eq 0) {
            'All recipients'
        } else {
            $recipientConditions -join ', '
        }
        if ($scopeDependsOnMatchLogic) {
            $scopeDescription += ' (only these users if the rule matches all conditions)'
        } elseif ($groupScopeLimitedByDomains) {
            $scopeDescription += ' (group membership not evaluated; only group members in these domains if the rule matches all conditions)'
        } elseif ($scopeDependsOnGroupMembership) {
            $scopeDescription += ' (group membership not evaluated)'
        }
        $recipientExceptions = @(
            $rule.ExceptIfRecipientDomainIs
            $rule.ExceptIfSentToMemberOf
            $rule.ExceptIfSentTo
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }
        if ($recipientExceptions.Count -gt 0) {
            $scopeDescription += "; exclusions: $($recipientExceptions -join ', ')"
        }

        $targetedUsers = @($policy.TargetedUsersToProtect | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $targetedUsersValue = if ($targetedUsers.Count -eq 0) { 'Not set' } else { "$($targetedUsers.Count) configured" }
        $ruleValue = if ($null -eq $rule) { 'Not found or disabled' } else { "$($rule.State): $scopeDescription" }
        $checks = @(
            [pscustomobject]@{ CheckName = 'Enabled'; Value = $policy.Enabled; Pass = $policy.Enabled -eq $true }
            [pscustomobject]@{ CheckName = 'PhishThresholdLevel'; Value = $policy.PhishThresholdLevel; Pass = $policy.PhishThresholdLevel -ge 3 }
            [pscustomobject]@{ CheckName = 'EnableTargetedUserProtection'; Value = $policy.EnableTargetedUserProtection; Pass = $policy.EnableTargetedUserProtection -eq $true }
            [pscustomobject]@{ CheckName = 'TargetedUsersToProtect'; Value = $targetedUsersValue; Pass = $targetedUsers.Count -gt 0 -and $targetedUsers.Count -le 350 }
            [pscustomobject]@{ CheckName = 'EnableOrganizationDomainsProtection'; Value = $policy.EnableOrganizationDomainsProtection; Pass = $policy.EnableOrganizationDomainsProtection -eq $true }
            [pscustomobject]@{ CheckName = 'EnableMailboxIntelligence'; Value = $policy.EnableMailboxIntelligence; Pass = $policy.EnableMailboxIntelligence -eq $true }
            [pscustomobject]@{ CheckName = 'EnableMailboxIntelligenceProtection'; Value = $policy.EnableMailboxIntelligenceProtection; Pass = $policy.EnableMailboxIntelligenceProtection -eq $true }
            [pscustomobject]@{ CheckName = 'EnableSpoofIntelligence'; Value = $policy.EnableSpoofIntelligence; Pass = $policy.EnableSpoofIntelligence -eq $true }
            [pscustomobject]@{ CheckName = 'TargetedUserProtectionAction'; Value = $policy.TargetedUserProtectionAction; Pass = $policy.TargetedUserProtectionAction -eq 'Quarantine' }
            [pscustomobject]@{ CheckName = 'TargetedDomainProtectionAction'; Value = $policy.TargetedDomainProtectionAction; Pass = $policy.TargetedDomainProtectionAction -eq 'Quarantine' }
            [pscustomobject]@{ CheckName = 'MailboxIntelligenceProtectionAction'; Value = $policy.MailboxIntelligenceProtectionAction; Pass = $policy.MailboxIntelligenceProtectionAction -eq 'Quarantine' }
            [pscustomobject]@{ CheckName = 'EnableFirstContactSafetyTips'; Value = $policy.EnableFirstContactSafetyTips; Pass = $policy.EnableFirstContactSafetyTips -eq $true }
            [pscustomobject]@{ CheckName = 'EnableSimilarUsersSafetyTips'; Value = $policy.EnableSimilarUsersSafetyTips; Pass = $policy.EnableSimilarUsersSafetyTips -eq $true }
            [pscustomobject]@{ CheckName = 'EnableSimilarDomainsSafetyTips'; Value = $policy.EnableSimilarDomainsSafetyTips; Pass = $policy.EnableSimilarDomainsSafetyTips -eq $true }
            [pscustomobject]@{ CheckName = 'EnableUnusualCharactersSafetyTips'; Value = $policy.EnableUnusualCharactersSafetyTips; Pass = $policy.EnableUnusualCharactersSafetyTips -eq $true }
            [pscustomobject]@{ CheckName = 'HonorDmarcPolicy'; Value = $policy.HonorDmarcPolicy; Pass = $policy.HonorDmarcPolicy -eq $true }
            [pscustomobject]@{ CheckName = 'Enabled matching rule and scope'; Value = $ruleValue; Pass = $scopePass }
        )

        [pscustomobject]@{
            Name = $policy.Name
            Checks = $checks
            Pass = @($checks | Where-Object { -not $_.Pass }).Count -eq 0
            Investigate = ($scopeDependsOnMatchLogic -or $scopeDependsOnGroupMembership) -and @($checks | Where-Object { -not $_.Pass }).Count -eq 1
            InvestigateReason = if ($scopeDependsOnMatchLogic) { 'MatchLogic' } elseif ($groupScopeLimitedByDomains) { 'GroupMembershipInDomains' } elseif ($scopeDependsOnGroupMembership) { 'GroupMembership' } else { $null }
        }
    }

    $testResult = @($policyReports | Where-Object { $_.Pass }).Count -gt 0
    $investigatePolicies = @(if (-not $testResult) { $policyReports | Where-Object { $_.Investigate } })
    $portalLink = 'https://security.microsoft.com/antiphishing'
    if ($testResult) {
        $testResultMarkdown = "Well done. An enabled anti-phishing policy and matching rule meet CIS recommendations ($portalLink).`n`n%TestResult%"
    } elseif ($investigatePolicies.Count -gt 0) {
        $policyList = "'$(@($investigatePolicies | ForEach-Object { Get-MtSafeMarkdown -Text ([string]$_.Name) }) -join "', '")'"
        $investigateReasons = @($investigatePolicies.InvestigateReason | Select-Object -Unique)
        $testResultMarkdown = if ($investigateReasons.Count -gt 1) {
            "Anti-phishing policies $policyList meet the other CIS recommendations, but the check can't confirm who their rules cover. A rule that targets groups depends on who is in the groups, and a rule that combines several kinds of conditions depends on whether it matches all or any of them (MC1546447). The scope line of each policy shows which case applies ($portalLink).`n`n%TestResult%"
        } elseif ($investigateReasons[0] -eq 'GroupMembershipInDomains' -and $investigatePolicies.Count -eq 1) {
            "Anti-phishing policy $policyList meets the other CIS recommendations, but its rule targets groups and only some accepted domains. If the rule matches all conditions, as rules created before the MC1546447 rollout do until they are edited, it covers only the group members in those domains. The rule does not show which logic applies and the check doesn't read group membership, so confirm that the group members in those domains make up a majority of users in the organization, as the CIS benchmark asks ($portalLink).`n`n%TestResult%"
        } elseif ($investigateReasons[0] -eq 'GroupMembershipInDomains') {
            "Anti-phishing policies $policyList meet the other CIS recommendations, but their rules target groups and only some accepted domains. If a rule matches all conditions, as rules created before the MC1546447 rollout do until they are edited, it covers only the group members in those domains. The rules do not show which logic applies and the check doesn't read group membership, so confirm that the group members in those domains make up a majority of users in the organization, as the CIS benchmark asks ($portalLink).`n`n%TestResult%"
        } elseif ($investigateReasons[0] -eq 'GroupMembership' -and $investigatePolicies.Count -eq 1) {
            "Anti-phishing policy $policyList meets the other CIS recommendations, but its rule targets groups. The check doesn't read group membership, so confirm that the groups cover a majority of users in the organization, as the CIS benchmark asks ($portalLink).`n`n%TestResult%"
        } elseif ($investigateReasons[0] -eq 'GroupMembership') {
            "Anti-phishing policies $policyList meet the other CIS recommendations, but their rules target groups. The check doesn't read group membership, so confirm that the groups cover a majority of users in the organization, as the CIS benchmark asks ($portalLink).`n`n%TestResult%"
        } elseif ($investigatePolicies.Count -eq 1) {
            "Anti-phishing policy $policyList meets the other CIS recommendations, but its rule adds users to domain or group targets. If the rule matches all conditions, as rules created before the MC1546447 rollout do until they are edited, it applies only to those users. If it matches any condition, it also covers the domains or groups. The rule does not show which logic applies, so move the users to a separate policy to make the scope explicit ($portalLink).`n`n%TestResult%"
        } else {
            "Anti-phishing policies $policyList meet the other CIS recommendations, but their rules add users to domain or group targets. If a rule matches all conditions, as rules created before the MC1546447 rollout do until they are edited, it applies only to those users. If it matches any condition, it also covers the domains or groups. The rules do not show which logic applies, so move the users to separate policies to make the scope explicit ($portalLink).`n`n%TestResult%"
        }
    } else {
        $testResultMarkdown = "No enabled anti-phishing policy and matching rule meet all CIS recommendations ($portalLink).`n`n%TestResult%"
    }

    $resultMd = "| Policy | Check Name | Value | Result |`n"
    $resultMd += "| --- | --- | --- | --- |`n"
    foreach ($policyReport in $policyReports) {
        foreach ($check in $policyReport.Checks) {
            $itemResult = if ($check.Pass) { '✅ Pass' } else { '❌ Fail' }
            $value = if ($null -eq $check.Value) { 'Not returned' } else { @($check.Value) -join ', ' }
            $resultMd += "| $(Get-MtSafeMarkdown -Text ([string]$policyReport.Name)) | $($check.CheckName) | $(Get-MtSafeMarkdown -Text $value) | $itemResult |`n"
        }
    }

    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $resultMd)
    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:($investigatePolicies.Count -gt 0)
    return $testResult
}
