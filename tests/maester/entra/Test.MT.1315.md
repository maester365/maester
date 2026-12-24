Groups that control requests, approvals or delegated management of a Tier 0 access package should have restricted membership management.

This check covers packages that grant a Tier 0 role directly or grant membership or ownership of a group with an active or eligible Tier 0 role. It checks:

- Groups eligible to request access or allowed to request on behalf of others.
- Primary and fallback approver groups at each required stage, including escalation groups when escalation is enabled.
- Groups assigned **Catalog owner**, **Access package manager** or **Access package assignment manager** for the relevant catalog or package.

Ordinary group managers should not decide who can request or approve privileged access, change the policy or assign the package directly. One unprotected stage fails the check even when other stages remain independent. The result does not imply that a request was approved. Users, group membership chains and attribute-only automatic assignments are outside this group check.

A role-assignable group or a cloud-only security group with assigned membership in a restricted management administrative unit (RMAU) meets the requirement. Dynamic and synchronized groups fail even in an RMAU because it does not control source attributes or on-premises membership. Microsoft 365 and mail-enabled security groups cannot be placed in an RMAU.

Tier 0 includes Application Administrator, Cloud Application Administrator, Conditional Access Administrator, Domain Name Administrator, Global Administrator, Hybrid Identity Administrator, Identity Governance Administrator, Intune Administrator, Partner Tier2 Support, Privileged Authentication Administrator, Privileged Role Administrator and Security Administrator.

With Azure connected to the same tenant, the check also covers Owner, User Access Administrator and Role Based Access Control Administrator at the **tenant root management group** only. This requires read access to root role assignments and eligibility schedules. Graph-only runs report that Azure was not assessed. With no applicable group references, the check is not applicable.

#### Remediation action

1. Open [Entitlement management](https://entra.microsoft.com/#view/Microsoft_AAD_ELM/Dashboard.ReactView) > **Access packages**. Review the package's **Resource roles** and remove any unnecessary privileged grants.
2. Under **Policies**, edit the affected policy. Restrict request eligibility and review the groups in every approval stage, including fallback and alternate approvers.
3. Under **Catalogs**, select the catalog and open **Roles and administrators**. Remove unnecessary delegation and give the remaining administrators only the role they need.
4. Replace each reported group with a dedicated role-assignable group where supported, or an assigned, cloud-only security group protected by an RMAU. Limit membership management to trusted administrators. Use restricted groups as references, not as package resources that entitlement management must update.
5. Save the changes and verify the request, approval and assignment workflows.

#### Related links

- [Assign Microsoft Entra roles through access packages](https://learn.microsoft.com/entra/id-governance/entitlement-management-roles)
- [Delegation and roles in entitlement management](https://learn.microsoft.com/entra/id-governance/entitlement-management-delegate)
- [Restricted management administrative units](https://learn.microsoft.com/entra/identity/role-based-access-control/admin-units-restricted-management)

<!--- Results --->
%TestResult%
