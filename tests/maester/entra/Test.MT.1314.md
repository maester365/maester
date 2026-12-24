Groups used for Tier 0 Privileged Identity Management (PIM) or nested under active Azure root role assignments should have restricted membership management.

This check examines groups directly eligible as **members or owners** of a group with an active or eligible Tier 0 role. It also checks group approvers at every enabled activation approval stage for the roles and for membership and ownership of those groups. It does not evaluate individual users, expand PIM eligibility or approver groups, or require approval to be enabled.

Ordinary group administrators or owners should not control privileged eligibility or approval through membership changes. An approver still needs a separate eligible requester. A finding identifies a group management problem, not proof that access was granted.

The check accepts a role-assignable group or a cloud-only security group with assigned membership in a restricted management administrative unit (RMAU). Dynamic and synchronized groups fail even inside an RMAU: source attributes and on-premises membership are managed elsewhere. Mail-enabled security groups and Microsoft 365 groups cannot be protected by an RMAU.

Tier 0 includes Application Administrator, Cloud Application Administrator, Conditional Access Administrator, Domain Name Administrator, Global Administrator, Hybrid Identity Administrator, Identity Governance Administrator, Intune Administrator, Partner Tier2 Support, Privileged Authentication Administrator, Privileged Role Administrator and Security Administrator.

With Azure connected to the same tenant, the check also covers Owner, User Access Administrator and Role Based Access Control Administrator at the **tenant root management group** only. Graph-only runs report that Azure was not assessed. With no applicable group references, the check is not applicable.

Azure RBAC grants active permissions through nested group membership. For each group with an **active** root role assignment, the check evaluates its nested groups at every depth, including those beneath synchronized groups. An RMAU protecting the parent does not protect its children. An eligible-only Azure role assignment does not trigger this expansion.

Use `Connect-Maester -IncludePreview` for the additional `PrivilegedEligibilitySchedule.Read.AzureADGroup` and `RoleManagementPolicy.Read.AzureADGroup` permissions. Azure coverage requires read access to root assignments, eligibility schedules and PIM policies.

#### Remediation action

1. In [Privileged Identity Management](https://entra.microsoft.com/#view/Microsoft_Azure_PIMCommon/CommonMenuBlade/~/quickStart), open **Groups** and review **Assignments** for both Member and Owner. Remove unnecessary group eligibility.
2. In **Microsoft Entra roles**, **Groups** or **Azure resources**, open **Settings** for the relevant role. Review each activation approval stage and keep independent, authorized approvers.
3. In [Groups](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/GroupsManagementMenuBlade/~/AllGroups), create a dedicated role-assignable group where supported. Alternatively, restrict an assigned, cloud-only security group with an RMAU. Limit who can manage it. Check compatibility first: an RMAU can prevent PIM, access reviews and entitlement management from changing the protected group.
4. For nested Azure groups, review the parent group's membership. Remove unnecessary nesting or protect each required nested group separately. Make changes to synchronized membership in the source directory.
5. Replace the reported group in the assignment or approval settings where needed. Save and verify that authorized administrators retain the required access.

#### Related links

- [PIM for Groups](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/concept-pim-for-groups)
- [Restricted management administrative units](https://learn.microsoft.com/entra/identity/role-based-access-control/admin-units-restricted-management)
- [Azure privileged administrator roles](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/privileged)
- [Azure RBAC and transitive group membership](https://learn.microsoft.com/azure/role-based-access-control/overview#groups)

<!--- Results --->
%TestResult%
