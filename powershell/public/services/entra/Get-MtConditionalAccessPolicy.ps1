function Get-MtConditionalAccessPolicy {
    <#
    .SYNOPSIS
    Returns standalone Conditional Access policies and effective policy plan rules.

    .DESCRIPTION
    Reads standalone policies and beta policy plans through the Graph session cache. Each plan rule is projected
    into the policy shape used by existing checks: inherited conditions are combined without dropping exclusions,
    and nested grant/session controls are exposed at the policy level. The rule retains its own ID and state,
    with planId, planDisplayName, planOwners, sourceType, sharedConditions and ruleConditions identifying its source.
    Owners are metadata only. Disabled and report-only rules retain their states and are not promoted to enabled.
    An empty plan inventory is valid. When the preview plans endpoint can't be read (400, 401, 403 or 404: a missing
    role, or a cloud without the preview), the standalone policies are returned and the run warns once that plan rules
    were not evaluated. Throttling, server errors and unsafe condition combinations still terminate the inventory
    instead of presenting partial data as complete. Reading requires CA read access, not write permissions.
    Delegated callers also need a supported Microsoft Entra role: Conditional Access Administrator is the least
    privileged built-in role supported for listing plans; an appropriate custom role is also supported.
    Policy.Read.All alone is not sufficient for every delegated caller. Existing CA checks read plans through
    the combined inventory; callers who can read standalone policies but not plans get standalone policies only.
    See https://learn.microsoft.com/graph/api/conditionalaccessroot-list-plans?view=graph-rest-beta

    .PARAMETER StandaloneOnly
    Returns only standalone policies, without reading the preview plans endpoint. This is an explicit inventory
    selection for callers that need original Graph policy objects, not a fallback used by security checks.

    .PARAMETER DisableCache
    Forwards an explicit diagnostic caller's cache choice. Security checks leave this switch unset.

    .EXAMPLE
    Get-MtConditionalAccessPolicy | Where-Object state -EQ enabled

    Returns enabled standalone policies and enabled plan rules with effective conditions.

    .EXAMPLE
    Get-MtConditionalAccessPolicy -StandaloneOnly

    Returns the standalone policy inventory without making a plans request.

    .LINK
    https://maester.dev/docs/commands/Get-MtConditionalAccessPolicy
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [switch] $StandaloneOnly,
        [switch] $DisableCache
    )

    Write-Verbose -Message 'Reading standalone Conditional Access policies and effective plan rules.'
    # riskRemediation and other newer grant controls are only returned with -IncludeUnknownEnumMembers.
    $policies = @(Invoke-MtGraphRequest -RelativeUri 'identity/conditionalAccess/policies' -ApiVersion beta -IncludeUnknownEnumMembers -DisableCache:$DisableCache -ErrorAction Stop)
    if ($StandaloneOnly) { return $policies }

    try {
        $plans = @(Get-MtConditionalAccessPolicyPlan -DisableCache:$DisableCache -ErrorAction Stop)
        # A refusal earlier in this session no longer applies, for example after the caller activated a role.
        $__MtSession.CaPlanReadWarning = $null
    } catch {
        # A missing role or a cloud without the preview: evaluate standalone policies and warn once.
        if (-not (Write-MtCaPlanReadWarning -ErrorRecord $_)) { throw }
        return $policies
    }
    $effectiveRules = [System.Collections.Generic.List[object]]::new()
    foreach ($plan in $plans) {
        foreach ($rule in @($plan.rules)) {
            $effectiveRules.Add((ConvertTo-MtConditionalAccessPolicy -Plan $plan -Rule $rule))
        }
    }
    return @($policies) + @($effectiveRules.ToArray())
}
