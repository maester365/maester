function Test-MtPurviewAiInsiderRiskPolicy {
    <#
    .SYNOPSIS
    Ensure a Microsoft Purview Insider Risk Management policy from the Risky AI usage template is configured and enabled.

    .DESCRIPTION
    Microsoft Purview Insider Risk Management ships a dedicated **Risky AI usage** policy template that detects
    risky prompts and responses inside Microsoft 365 Copilot and other AI apps captured by DSPM for AI — for example
    prompts attempting jailbreaks, harmful content generation, or extraction of sensitive information.

    Without a Risky AI usage policy enabled, alerts on risky Copilot/AI app interactions are not generated and
    Insider Risk reviewers have no triage queue for AI misuse.

    The test passes if at least one Insider Risk Management policy based on the Risky AI usage template is enabled.

    Requires Microsoft 365 E5 or the Insider Risk Management add-on.

    .EXAMPLE
    Test-MtPurviewAiInsiderRiskPolicy

    Returns true if a Risky AI usage Insider Risk policy is enabled.

    .LINK
    https://maester.dev/docs/commands/Test-MtPurviewAiInsiderRiskPolicy
    #>
    [MaesterTest(
        Id = 'MT.1174',
        Title = 'Insider Risk Management policy for Risky AI usage is enabled.',
        Product = 'purview',
        Feature = 'insider-risk-management',
        Area = 'logging-and-detection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1213',
        Control = 'nist-800-53-r5:SI-4',
        Service = ('Graph', 'SecurityCompliance'),
        Author = 'OfirGavish'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Test-MtPurviewAiInsiderRiskPolicy: Checking for Insider Risk Management policies using the Risky AI usage template."

    try {
        $policies = Invoke-MtExoCommand -Service SecurityCompliance -Command Get-InsiderRiskPolicy
    } catch {
        $exception = $_.Exception
        $errorId = $_.FullyQualifiedErrorId
        $message = $exception.Message

        if ($exception.Response -and $exception.Response.StatusCode -in @(401, 403)) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } elseif (
            $exception -is [System.Management.Automation.CommandNotFoundException] -or
            $errorId -match 'CommandNotFoundException' -or
            $message -match "The term 'Get-InsiderRiskPolicy' is not recognized" -or
            $message -match 'Get-InsiderRiskPolicy.*(is unavailable|not available|was not found)'
        ) {
            # IRM cmdlets are unavailable when the tenant is not licensed for Insider Risk Management.
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "Get-InsiderRiskPolicy is unavailable. Microsoft 365 E5 or the Insider Risk Management add-on is required."
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    # The Risky AI usage template surfaces as an InsiderRiskScenario value such as 'RiskyAIUsage'.
    # Match permissively on policy name or scenario to handle SKU/template renames over time.
    $aiPolicies = @($policies | Where-Object {
            $_.InsiderRiskScenario -match 'AI' -or
            $_.Name -match 'Risky\s*AI' -or
            $_.Name -match 'AI\s*Usage' -or
            $_.PolicyTemplate -match 'AI'
        })

    $enabledAiPolicies = @($aiPolicies | Where-Object { $_.Enabled -eq $true })
    $testResult = $enabledAiPolicies.Count -ge 1

    $portalLink = "https://purview.microsoft.com/insiderriskmgmt/policies"

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has at least one [Insider Risk Management policy]($portalLink) "
        $testResultMarkdown += "based on the Risky AI usage template enabled.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Your tenant does not have an enabled [Insider Risk Management policy]($portalLink) "
        $testResultMarkdown += "based on the Risky AI usage template.`n`n"
        $testResultMarkdown += "> **Risk:** Risky prompts and responses inside Microsoft 365 Copilot and other AI apps will not "
        $testResultMarkdown += "generate Insider Risk alerts, and reviewers will have no triage queue for AI misuse.`n`n%TestResult%"
    }

    $passResult = "✅ Pass"
    $failResult = "❌ Fail"
    $result = "| Name | Status | Scenario | Enabled |`n"
    $result += "| --- | --- | --- | --- |`n"
    if ($aiPolicies.Count -eq 0) {
        $result += "| _No Risky AI usage policies found_ | $failResult | - | - |`n"
    } else {
        foreach ($item in ($aiPolicies | Sort-Object -Property Name)) {
            $itemResult = if ($item.Enabled) { $passResult } else { $failResult }
            $result += "| $($item.Name) | $itemResult | $($item.InsiderRiskScenario) | $($item.Enabled) |`n"
        }
    }

    $testResultMarkdown = $testResultMarkdown -replace "%TestResult%", $result

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
