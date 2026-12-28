Microsoft Entra app management policies can restrict new credentials for application registrations and service principals.

#### How this test works

The test checks that both default scopes block password addition. Existing secrets are outside this check.

The default policy and its `passwordAddition` restriction must be enabled. Report mode only records events. A missing or null start date or the minimum date covers all creation dates. A later date leaves older objects outside the rule, even if none currently exist.

Unlike CIS.M365.5.1.5.3, this test checks enabled custom policies as well. A policy that omits a restriction inherits it. A weaker setting matters only if the policy applies to at least one object. The test reads those assignments with Microsoft Graph using Policy.Read.All and Application.Read.All. A denied read can leave the result unverified.

The test notes when an active restriction exempts callers with a [custom security attribute](https://learn.microsoft.com/graph/api/resources/appmanagementpolicyactorexemptions?view=graph-rest-1.0) without changing the result.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), review the default app management policy and the policies assigned to individual applications or service principals.
2. Move workloads to managed identities, federated credentials, or certificates before blocking password addition.
3. Apply the rule to all creation dates in both scopes. Review assigned exceptions and switch the restriction from report mode to enforcement after assessing the impact.

#### Related links

* [CISA SCuBA 2.0.0, MS.AAD.5.5v1](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/baselines/aad.md#msaad55v1)
* [Configure app management policies](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-app-management-policies)
* [List policy assignments](https://learn.microsoft.com/graph/api/appmanagementpolicy-list-appliesto?view=graph-rest-beta)

<!--- Results --->
%TestResult%
