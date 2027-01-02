1.1.1 (L1) Ensure Administrative accounts are cloud-only

Administrative accounts are special privileged accounts that could have varying levels of access to data, users, and settings. Regular user accounts should never be utilized for administrative tasks and care should be taken, in the case of a hybrid environment, to keep administrative accounts separate from on-prem accounts. Administrative accounts should not have applications assigned so that they have no access to potentially vulnerable services (EX. email, Teams, SharePoint, etc.) and only access to perform tasks as needed for administrative purposes. **Ensure user members of directory roles whose names contain `Administrator`, or the `Global Reader` role, are not On-premises sync enabled.** Members of role-assigned groups are included, and the check reports an error if a group's members cannot be read.

#### Rationale

In a hybrid environment, having separate accounts will help ensure that in the event of a breach in the cloud, that the breach does not affect the on-prem environment and vice versa.

#### Impact

Administrative users will need to utilize login/logout functionality to switch accounts when performing administrative tasks, which means they will not benefit from SSO. This will require a migration process from the 'daily driver' account to a dedicated admin account. Once the new admin account is created, permission sets should be migrated from the 'daily driver' account to the new admin account. This includes both M365 and Azure RBAC roles. Failure to migrate Azure RBAC roles could prevent an admin from seeing their subscriptions/resources while using their admin account. Migrate every role assignment, including Microsoft Entra and Azure RBAC roles that are eligible through Privileged Identity Management, not only the active ones.

When Conditional Access requires a compliant or Microsoft Entra hybrid joined device, the admin account has to sign in from a browser that passes the device identity, for example a separate Microsoft Edge work profile on Windows. Private browsing windows fail the device check and are blocked.

This check also lists **indirectly privileged users** who would fail it: users with no administrative role who can obtain one, such as owners of an application with a privileged Microsoft Graph permission, or owners of a role-assignable group that holds a privileged role. They are shown under **Also effectively privileged** and do not change the result, which follows the benchmark's scope. Set `IncludeIndirectlyPrivilegedUsers` to `false` in the Maester configuration to leave them out. [MT.1328](https://maester.dev/docs/tests/MT.1328) lists every indirectly privileged user.

#### Remediation action

Remediation will require first identifying the privileged accounts that are synced from onpremises and then creating a new cloud-only account for that user. Once a replacement account is established, the hybrid account should have its role reduced to that of a nonprivileged user or removed depending on the need.

#### Related links

* [Microsoft 365 Admin Center](https://admin.microsoft.com)
* [Add users and assign licenses in Microsoft 365](https://learn.microsoft.com/microsoft-365/admin/add-users/add-users?view=o365-worldwide)
* [Step 2. Protect your Microsoft 365 privileged accounts](https://learn.microsoft.com/microsoft-365/enterprise/protect-your-global-administrator-accounts?view=o365-worldwide)
* [9. Use cloud native accounts for Microsoft Entra roles](https://learn.microsoft.com/entra/identity/role-based-access-control/best-practices#9-use-cloud-native-accounts-for-microsoft-entra-roles)
* [What is Microsoft Entra?](https://learn.microsoft.com/entra/fundamentals/what-is-entra)
* [Microsoft Entra built-in roles](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 1.1.1](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
