Only allowlisted tenants should administer this tenant through **GDAP or Microsoft Entra Tenant Governance**.

Both features let administrators of another tenant hold Microsoft Entra roles in yours. An attacker who compromises that tenant can use those roles, so each such tenant should be one you have approved in the [`DelegatedAdminTenants`](https://maester.dev/docs/configuration/delegated-admin-tenants) setting.

This check fails when a tenant that is not allowlisted:

* **governs this tenant through Tenant Governance**, in a relationship that is not terminated (a pending termination still grants its roles), or
* **is a GDAP partner** with remote tenant groups in this tenant.

Microsoft Graph returns GDAP relationships only to the partner, so a relationship without remote tenant groups is not visible here; the full list is on [Partner relationships](https://go.microsoft.com/fwlink/p/?linkid=2074649). Legacy DAP, CSP partner records and service-provider marks in the cross-tenant access settings are shown for information and do not change the verdict. If a relationship source cannot be read, an otherwise passing result is **Investigate**. With a Microsoft Entra ID Governance licence, the result also shows each tenant's inbound admin app sign-ins of the last month; set `IncludeTenantDiscovery` to `$false` to skip them. The [Delegated admin tenants](https://maester.dev/docs/configuration/delegated-admin-tenants) page explains how the partners are identified and how to find their tenant IDs.

The result contains administrative relationships, roles and partner contacts. Treat it as confidential.

#### Remediation action

1. For each unallowlisted **GDAP partner or governing tenant**, confirm whether it should administer your tenant. Add its tenant ID to `DelegatedAdminTenants` only if approved.
2. For **Tenant Governance**, open the [Microsoft Entra admin center](https://entra.microsoft.com), then **Tenant governance** > **Governing tenants**. Review granted roles and provisioned applications. Terminate unnecessary relationships where the policy permits, or ask the governing tenant to terminate them.
3. For **GDAP**, open [Partner relationships](https://go.microsoft.com/fwlink/p/?linkid=2074649) in the Microsoft 365 admin center under **Settings**. Review each relationship's roles and expiration; remove unnecessary delegated access or ask the partner to reduce privileges.
4. For an **Investigate** result, restore access to unreadable assessment sources or verify the former governing tenant's relationship on the Partner relationships page, then rerun the check.

#### Related links

* [Governance relationships in Microsoft Entra Tenant Governance](https://learn.microsoft.com/entra/id-governance/tenant-governance/governance-relationships)
* [Introduction to granular delegated admin privileges (GDAP)](https://learn.microsoft.com/partner-center/customers/gdap-introduction)
* [Customer-led removal of a GDAP relationship](https://learn.microsoft.com/partner-center/customers/gdap-customer-terminate)
* [Microsoft Graph remote tenant groups](https://learn.microsoft.com/graph/api/resources/remotetenantgroup?view=graph-rest-beta)
* [GDAP FAQ for customers: GDAP service principals in the customer tenant](https://learn.microsoft.com/partner-center/customers/gdap-migration-faq#what-are-the-two-microsoft-entra-gdap-service-principals-that-are-created-in-the-customer-s-tenant-)
* [Signals and metrics for tenant discovery](https://learn.microsoft.com/entra/id-governance/tenant-governance/signals-metrics)

<!--- Results --->
%TestResult%
