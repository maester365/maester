Some users hold no administrator role but can still make themselves Global Administrator. They are **indirectly privileged users**, and the admin role reviews that most organizations run do not show them.

For example, the automation app **HR Sync** has the Microsoft Graph permission `RoleManagement.ReadWrite.Directory`. Sam on the helpdesk is an owner of HR Sync, or Cloud Application Administrator on HR Sync only. Sam can add a secret to HR Sync and sign in as the app, where Sam's own MFA and Conditional Access do not apply, and then make themselves Global Administrator.

This check lists users who hold no privileged directory role but can obtain one in one of these ways:

- **Owner of application**: owner of the app registration or enterprise application of a privileged application.
- **Role limited to application**: a role scoped to a privileged application that can change its credentials or owners ([MT.1327](https://maester.dev/docs/tests/MT.1327)).
- **Owner of role-assignable group**: owner of a group that holds a privileged role, who can add themselves to it.
- **Eligible in role-assignable group**: eligible member or owner of such a group in PIM for Groups, who can activate the membership.

An application is privileged when it has a Microsoft Graph application permission that [MT.1050](https://maester.dev/docs/tests/MT.1050) or [MT.1051](https://maester.dev/docs/tests/MT.1051) reports, or a privileged Microsoft Entra role for the whole tenant. Users who already hold a privileged role and the emergency access accounts in the Maester configuration (`EmergencyAccessAccounts`) are left out. A group that owns an application passes the path to its members.

The check fails for each such user, as [MT.1077](https://maester.dev/docs/tests/MT.1077) and [MT.1078](https://maester.dev/docs/tests/MT.1078) do for owners of privileged apps. Some of this access is deliberate: then the user is an administrator in practice and should be protected like one. Other checks for administrators, such as ASD ISM-1175 (no mailbox) and ISM-1648 (no inactive accounts), also check these users.

#### Remediation action

For each user listed, in order of preference:

1. **Reduce the application's permissions** if it doesn't need something as strong as the one listed. This removes the risk for everyone who manages it.
2. **Remove the access** if the user doesn't need it: remove them as an owner in **Owners**, or remove the role assignment in **Roles and administrators** of the application or group in the [Microsoft Entra admin center](https://entra.microsoft.com).
3. **If they need it, treat them as an administrator**: use a separate cloud-only admin account with phishing-resistant MFA, and make the group membership or role eligible in Privileged Identity Management with approval. This reduces the risk but doesn't remove it.

An [app instance property lock](https://learn.microsoft.com/entra/identity-platform/howto-configure-app-instance-property-locks) on credentials stops owners of the enterprise application from adding a secret, but not owners of the app registration.

#### Related links

* [Securing privileged access](https://learn.microsoft.com/entra/identity/role-based-access-control/security-planning)
* [Overview of enterprise application ownership](https://learn.microsoft.com/entra/identity/enterprise-apps/overview-assign-app-owners)

<!--- Results --->
%TestResult%
