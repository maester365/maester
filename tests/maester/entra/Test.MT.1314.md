Unprotected groups in Tier 0 PIM and Azure root role paths allow lower-privileged admins or group owners to escalate to Tier 0.

A compromised Tier 1 admin (e.g. Groups Administrator) or non-Tier 0 group owner can exploit unprotected groups via:

- **PIM for Groups eligibility:** PIM allows nesting a standard group as an **eligible member or owner** of a Tier 0 role-assignable group (RAG) or Azure root role group. Adding an account enables Tier 0 activation—or, for eligible ownership, adding active members or weakening PIM policies.
- **PIM activation approvers:** Adding a second controlled account to an unprotected approver group (primary or escalation, at any enabled stage for Tier 0 Entra roles, Azure root roles, or Tier 0 group policies) bypasses PIM's self-approval block when paired with an eligible account.
- **Azure root roles and nesting:** Modifying an unprotected group assigned an active or eligible Azure root role—or any nested group at any depth under an **active** Azure root role group (including synced parents)—grants tenant-wide Azure control. Parent RMAUs do not protect nested children; eligible-only assignments are not expanded.

Referenced groups pass only if they are **RAGs** or cloud-only, assigned security groups in a **restricted management administrative unit (RMAU)** with non-`Public` visibility. Dynamic, synced, mail-enabled security, and non-RAG Microsoft 365 groups fail.

PIM for Groups supports cloud-only, assigned security and Microsoft 365 groups. The check reads their eligibility and approval policies even when a Microsoft 365 group is not role-assignable. It skips PIM queries for dynamic, synced, mail-enabled security and RMAU-managed groups. Users, transitive PIM chains, and approval enforcement are not assessed.

**Tier 0 scope:** Entra roles (Application, Cloud Application, Conditional Access, Domain Name, Global, Hybrid Identity, Identity Governance, Intune, Privileged Authentication, Privileged Role, Security Administrator, Partner Tier2 Support) and, when Azure is connected to the same tenant, Owner, User Access Administrator, and Role Based Access Control Administrator assignments at Azure **root scope (`/`)** or the **tenant root management group**. Graph-only runs skip Azure, and so do runs where the account cannot read role assignments at the tenant root management group; the result says so. No references returns Not Applicable. Use `Connect-Maester -IncludePreview` for PIM group read scopes.

#### Remediation action

| Failing group | Fix | Gotchas |
| --- | --- | --- |
| **PIM / Access Reviews / Entitlement Management** managed (e.g. PIM-enabled Azure root group) | Create a **new RAG**, migrate assignments/PIM settings, retire old group | **No RMAU** (breaks PIM/governance writes). `isAssignableToRole` is creation-time only (GA/PRA; 500-RAG limit). |
| **Static cloud-only security reference** (approver or non-PIM eligible group) | Add to an **RMAU** (`Private`) or replace with a **new RAG** | **Never put a RAG in an RMAU** (locks out all edits until removed). `Public` permits self-service join. |
| **Mail-enabled security** or **M365** group | Replace with a **new RAG** or **RMAU** security group | No RMAU; mail-enabled security groups cannot be RAGs (exposed to Exchange Online RBAC). PIM emails members directly. Use a role-assignable M365 group only if required. |
| **Dynamic** or **synced** group | Replace with a cloud-only, assigned **RAG** or **RMAU** security group | **RMAU does not fix these**—User/Helpdesk Admin attribute edits and on-prem AD writes bypass it. |
| **Active Azure root group with nested children** | Flatten into a **new RAG** (or PIM), or RMAU-protect parent and **every child** | **RAGs block active nesting.** Parent RMAU does not protect children; avoid RMAU on PIM-managed groups. |

1. In [PIM](https://entra.microsoft.com/#view/Microsoft_Azure_PIMCommon/CommonMenuBlade/~/quickStart), remove unnecessary **Member**/**Owner** group eligibility and review primary/escalation approval stages.
2. In [Groups](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/GroupsManagementMenuBlade/~/AllGroups), apply the table above and remove unnecessary nesting under active Azure root role groups.
3. Remove non-Tier 0 **Group Owners** from RAGs (prefer none), restrict **RMAU-scoped** roles (and custom `administrativeUnits/members/update` roles) to Tier 0 admins, and verify access.

#### Related links

- [PIM for Groups](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/concept-pim-for-groups)
- [Role-assignable groups](https://learn.microsoft.com/entra/identity/role-based-access-control/groups-concept)
- [Restricted management administrative units](https://learn.microsoft.com/entra/identity/role-based-access-control/admin-units-restricted-management)
- [Protection of privileged users and groups by RMAUs](https://www.cloud-architekt.net/restricted-management-administrative-unit/)
- [Azure privileged roles](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/privileged)
- [Elevate access to manage all Azure subscriptions and management groups](https://learn.microsoft.com/azure/role-based-access-control/elevate-access-global-admin)
- [Azure RBAC and nested groups](https://learn.microsoft.com/azure/role-based-access-control/overview#groups)

<!--- Results --->
%TestResult%
