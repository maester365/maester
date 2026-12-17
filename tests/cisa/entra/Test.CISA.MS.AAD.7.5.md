Provisioning users to highly privileged roles SHALL NOT occur outside of a PAM system.

Rationale: Provisioning users to privileged roles within a PAM system enables enforcement of numerous privileged access policies and monitoring. If privileged users are assigned directly to roles in the M365 admin center or via PowerShell outside of the context of a PAM system, a significant set of critical security capabilities are bypassed.

Maester excludes an assignment made outside PIM only when its user or group is listed in `GlobalSettings.EmergencyAccessAccounts` in `maester-config.json`, the same exception CISA.MS.AAD.7.4 makes for permanent assignments. Excluded assignments are still listed in the results, marked **Excluded**. Each entry must resolve to its directory object ID. See [Emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts).

#### Remediation action

This assessment requires access to the Entra PIM API. If the API returns `AadPremiumLicenseRequired`, Maester skips the check with `NotLicensedEntraIDP2OrGovernance`, even if the tenant's service plans list a qualifying licence. A skip is not evidence that the requirement is satisfied; other API errors are not treated as licence skips.

1. In **Entra admin center** select **Show more** > **Roles & admins** and then select **[All roles](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/RolesManagementMenuBlade/~/AllRoles)**.

    Perform the steps below for each highly privileged role. We reference the **Global Administrator** role as an example.

2. Select the **Global Administrator** role.
3. Under **Manage**, select **Assignments** and click the **Active assignments** tab.
4. For each user or group listed, examine the value in the Start time column. If it contains a value of -, this indicates the respective user/group was assigned to that role outside of Entra ID PIM. If the role was assigned outside of Entra ID PIM, delete the assignment and recreate it using Entra ID PIM, unless its user or group is listed in `GlobalSettings.EmergencyAccessAccounts`.

#### Related links

* [Entra admin center - Roles and administrators | All roles](https://entra.microsoft.com/#view/Microsoft_Azure_PIMCommon/ResourceMenuBlade/~/roles/resourceId//resourceType/tenant/provider/aadroles)
* [CISA 7.5 Highly Privileged User Access - MS.AAD.7.5v1](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/baselines/aad.md#msaad75v1)
* [CISA ScubaGear Rego Reference](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/Rego/AADConfig.rego#L907)
* [Emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts)

<!--- Results --->
%TestResult%
