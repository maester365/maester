A role limited to one application looks like least privilege. If that application is privileged, the person who holds the role is too.

For example, the automation app **HR Sync** has the Microsoft Graph permission `RoleManagement.ReadWrite.Directory`. Sam on the helpdesk is Cloud Application Administrator on HR Sync only. Sam can add a secret to HR Sync and sign in as the app, where Sam's own MFA and Conditional Access do not apply, and then make themselves Global Administrator.

Sam has no tenant-wide admin role, but is effectively a privileged user. Treat Sam that way, or remove the access.

This check reports the roles that are limited to one privileged application and allow changes to its credentials or owners. It reads active assignments of built-in and custom roles, and eligible ones when the licensing and role APIs support them. A group appears once per assignment without listing its members.

An application is privileged when it has a Microsoft Graph application permission that [MT.1050](https://maester.dev/docs/tests/MT.1050) or [MT.1051](https://maester.dev/docs/tests/MT.1051) reports, or a privileged Microsoft Entra role for the whole tenant.

The check leaves out:

- Deleted applications. The role assignment can remain, but nobody can change the application anymore.
- Managed identities.
- Enterprise applications with an [app instance property lock](https://learn.microsoft.com/entra/identity-platform/howto-configure-app-instance-property-locks) that protects credentials used for verification. The lock does not protect the app registration, so a role on the registration is still reported.

For an application that is registered in another tenant, Maester cannot read the lock and returns **Investigate** with the assignment to review.

The same assignment can pass in Microsoft's [Zero Trust Assessment](https://maester.dev/docs/packs/zero-trust-assessment) and fail here. Its test 25384 accepts an active Application Administrator assignment that is limited to one application, without looking at what that application can do.

#### Remediation action

For each assignment in the report, in order of preference:

1. **Reduce the application's permissions and roles** if it doesn't need something as strong as the one listed. This removes the risk for everyone who manages the application. When the test finds a Microsoft Graph permission, it doesn't list the application's tenant-wide roles, so check those too, then run the test again.
2. **Remove the role assignment** if the person doesn't need it. In the [Microsoft Entra admin center](https://entra.microsoft.com), open the application under **App registrations** or **Enterprise apps**, then **Roles and administrators**. The **Owners** page does not show these assignments.
3. **If they do need it, treat them as a privileged administrator.** Make the role eligible in Privileged Identity Management with approval, use a separate cloud-only admin account with phishing-resistant MFA, and include the role in access reviews. This reduces the risk but doesn't remove it, so the test still fails.

#### Related links

* [Assign a Microsoft Entra role with restricted scope in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-how-to-add-role-to-user#assign-a-role-with-restricted-scope)
* [Create an access review of Microsoft Entra roles in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-create-roles-and-resource-roles-review)
* [MT.1077](https://maester.dev/docs/tests/MT.1077) and [MT.1078](https://maester.dev/docs/tests/MT.1078), for the owners of privileged applications

<!--- Results --->
%TestResult%
