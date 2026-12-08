Members of governed groups should come from access package assignments.

A group that is a resource in an entitlement management catalog is meant to be granted through access packages, so access is approved, reviewed and expires. The **Access Drift** report of ID Governance shows where that is not the case:

* **Unauthorized access:** a direct member without an access package assignment. It skips approval, reviews and expiry, and lets anyone who controls the group keep access.
* **Missing assignments:** an access package assignment whose group membership was never provisioned.

The check fails on either kind of drift (set `IncludeMissingAccess` to `$false` to fail on unauthorized access only) and is skipped when no catalog contains a non-role-assignable group. Role-assignable groups are checked by MT.1256, and nested group membership is not covered. The report is in preview and refreshed about once a day, so a fix shows up only after the next refresh. With delegated access, only the catalogs the signed-in user can read are checked.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) and browse to **ID Governance** > **Reports** > **Access Drift**.
2. On the **Groups** tab, sort or filter by **Unauthorized access**, and select a resource name to open its drift details, or select a catalog (📚) in the results below to open them directly.
3. For each identity with **Unauthorized access**, find out who granted the access and whether it is needed:
    * If it is needed, [assign the user to an access package](https://learn.microsoft.com/entra/id-governance/entitlement-management-access-package-assignments#directly-assign-an-identity) from the drift details page. The access package picker is scoped to the resource's catalog and shows which access packages include the resource.
    * If it is not needed, select **View group** and remove the group membership.
4. For users with **Missing assignments**, [reprocess their access package assignments](https://learn.microsoft.com/entra/id-governance/entitlement-management-reprocess-access-package-assignments) from the drift details page.
5. Prevent new drift: remove group owners who grant access directly, and use access reviews on the access packages.
6. Changes apply to the resource within a few minutes, but the report, and this check, show them only after the next refresh.

#### Related links

* [View access package drift reports](https://learn.microsoft.com/entra/id-governance/entitlement-management-reports#view-access-package-drift)
* [Directly assign an identity to an access package](https://learn.microsoft.com/entra/id-governance/entitlement-management-access-package-assignments#directly-assign-an-identity)
* [Reprocess access package assignments](https://learn.microsoft.com/entra/id-governance/entitlement-management-reprocess-access-package-assignments)
* [Microsoft Graph - List accessDriftSummary](https://learn.microsoft.com/graph/api/accessdriftsummary-list?view=graph-rest-beta)
* [What is entitlement management?](https://learn.microsoft.com/entra/id-governance/entitlement-management-overview)

<!--- Results --->
%TestResult%
