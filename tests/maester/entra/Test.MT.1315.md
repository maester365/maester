Unprotected groups controlling Tier 0 access packages or catalogs allow lower-privileged admins or group owners to escalate to Tier 0.

Access packages can grant Tier 0 directly (Entra role) or via groups (Tier 0 role, Azure root role, PIM-eligible Tier 0, or active Azure root nested groups). A compromised Tier 1 admin (e.g. Groups Administrator) or non-Tier 0 group owner can exploit unprotected groups in:

- **Request eligibility and on-behalf requestors:** Adding an account lets the attacker request a Tier 0 access package (escalating immediately if approval is disabled or compromised).
- **Approvers (primary, fallback, escalation):** An unprotected group puts its approval stage at risk. The check flags each such group. Controlling one stage does not bypass other required stages.
- **Entitlement Management roles:** **Catalog owner** or **Access package manager** groups let an attacker weaken policies or create a Tier 0 package from a catalog resource (checked even without a Tier 0 package). **Access package assignment manager** groups allow direct assignment, bypassing eligibility and approvals.

Passes only for a **role-assignable group (RAG)** or a cloud-only, assigned security group in a **restricted management administrative unit (RMAU)** with non-`Public` visibility. Dynamic, synced, mail-enabled security, and non-RAG Microsoft 365 groups fail. Users, transitive group chains, and attribute-only auto-assignment policies are outside this check (auto-assignment remains exposed to User Administrators).

**Tier 0 scope:** Entra roles (Application, Cloud Application, Conditional Access, Domain Name, Global, Hybrid Identity, Identity Governance, Intune, Privileged Authentication, Privileged Role, Security Administrator, Partner Tier2 Support) and, when Azure is connected to the same tenant, Owner, User Access Administrator, and Role Based Access Control Administrator assignments at Azure **root scope (`/`)** or the **tenant root management group**. Graph-only runs skip Azure, and so do runs where the account cannot read role assignments at the tenant root management group; the result says so. No references returns Not Applicable. Use `Connect-Maester -IncludePreview` to read PIM group eligibility.

#### Remediation action

| Failing group | Fix | Gotchas |
| --- | --- | --- |
| **Static cloud-only security reference** (eligibility, on-behalf, approver, EM role) **not** PIM/EM/AR-managed | Add to an **RMAU** (`Private`) or replace with a **new RAG** | EM can **read** RMAU groups. **Never put a RAG in an RMAU** (locks out all edits until removed). `Public` permits self-service join. |
| **Reference group managed by PIM, Access Reviews, or EM** | Create a **new RAG**, migrate governance, replace reference | **No RMAU** (breaks PIM/EM/AR writes). `isAssignableToRole` is creation-time only (GA/PRA; 500-RAG limit). |
| **Target resource group** assigned **by** an access package | Use a **RAG**, or manage Tier 0 roles in **PIM** | EM cannot **write** to RMAU groups. Microsoft recommends managing privileged Entra roles in PIM, not EM. |
| **Mail-enabled security** or **M365** group | Replace with a **new RAG** or **RMAU** security group | No RMAU; mail-enabled security groups cannot be RAGs (exposed to Exchange Online RBAC). EM emails members directly. Use a role-assignable M365 group only if required. |
| **Dynamic** or **synced** group | Replace with a cloud-only, assigned **RAG** or **RMAU** security group | **RMAU does not fix these**—User/Helpdesk Admin attribute edits and on-prem AD writes bypass it. |

1. In [Entitlement management](https://entra.microsoft.com/#view/Microsoft_AAD_ELM/Dashboard.ReactView), remove unnecessary Tier 0 **Resource roles** from packages **and** orphaned Tier 0 **Resources** from catalogs (leaving them in the catalog still triggers Catalog owner / Access package manager findings).
2. Restrict **Policies** (eligibility, on-behalf, primary/fallback/escalation approvers) and **Roles and administrators**; protect or replace remaining reported groups in [Groups](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/GroupsManagementMenuBlade/~/AllGroups) per the table above.
3. Remove non-Tier 0 **Group Owners** from RAGs (prefer none), restrict **RMAU-scoped** roles (and custom `administrativeUnits/members/update` roles) to Tier 0 admins, and verify workflows.

#### Related links

- [Entra roles in access packages](https://learn.microsoft.com/entra/id-governance/entitlement-management-roles)
- [Delegation in entitlement management](https://learn.microsoft.com/entra/id-governance/entitlement-management-delegate)
- [Role-assignable groups](https://learn.microsoft.com/entra/identity/role-based-access-control/groups-concept)
- [Restricted management administrative units](https://learn.microsoft.com/entra/identity/role-based-access-control/admin-units-restricted-management)
- [Entra Access Packages Part 2: Escalations](https://securitylabs.datadoghq.com/articles/entra-access-packages-part-2-escalations/)

<!--- Results --->
%TestResult%
