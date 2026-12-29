A compromised agent identity can act on its own. Conditional Access can block an agent when Microsoft Entra ID Protection detects high risk.

#### How this test works

At least one enabled policy must block all agent identities at high risk for all client types. The risk list may also include other levels. The policy must cover all resources (`All`) or all agent resources (`AllAgentIdResources`). MT.1181 requires all resources and does not check the client type list.

An agent or resource exclusion or filter narrows the scope. The results list affected policies by name. ScubaGear can accept configured agent exceptions. Maester does not infer that an exclusion is approved. Report-only policies do not enforce a block.

The test uses the same license requirement as MT.1181. The baseline excludes GCC High and DoD.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Conditional Access** > **Policies**.
2. Select all agent identities and all resources or all agent resources. Check the assignments for exclusions and filters.
3. Include **High** under **Agent risk**, target all client types, and select **Block access**.
4. Review the impact in report-only mode before enabling the policy.

#### Related links

* [CISA SCuBA 2.0.0, MS.AAD.9.1v1](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/baselines/aad.md#msaad91v1)
* [Block access by high-risk agent identities](https://learn.microsoft.com/entra/identity/conditional-access/policy-agent-block-high-risk)

<!--- Results --->
%TestResult%
