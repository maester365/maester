Limiting an administrative role to one application reduces the number of applications its holder can manage. If that application has privileged access, the holder may be able to add a credential or make someone an owner. A person who signs in as the application can then use its permissions.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), open **Entra ID** and select **App registrations** or **Enterprise apps**.
2. Select the application in the report and open **Roles and administrators**. Review the active and eligible assignments for the listed role. The **Owners** page does not show these assignments.
3. Remove unnecessary assignments. If the role is still needed, review the application's Microsoft Graph application permissions and tenant-wide Microsoft Entra roles and remove any privileges it no longer needs.

An application counts as privileged when it has a Microsoft Graph application permission that MT.1050 or MT.1051 reports, or a privileged Microsoft Entra role for the whole tenant.

Maester checks built-in and custom roles that allow changes to credentials or owners. It checks eligible assignments when the licensing and role APIs support them. A group appears once per assignment without listing its members.

A role assignment can remain after its application is deleted. The check ignores it, because nobody can change a deleted application.

The check excludes managed identities. An [app instance property lock](https://learn.microsoft.com/entra/identity-platform/howto-configure-app-instance-property-locks) that protects credentials used for verification excludes the enterprise application. The lock leaves the app registration editable. For an application that is registered in another tenant, Maester cannot read the lock and returns **Investigate** with the assignment to review.

See [MT.1050](https://maester.dev/docs/tests/MT.1050) and [MT.1051](https://maester.dev/docs/tests/MT.1051) for the application permissions and [MT.1077](https://maester.dev/docs/tests/MT.1077) for a review of owners.

<!--- Results --->
%TestResult%
