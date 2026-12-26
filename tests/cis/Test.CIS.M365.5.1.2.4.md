5.1.2.4 (L1) Ensure access to the Entra admin center is restricted

**Restrict access to Microsoft Entra admin center** stops non-administrators from loading the pages they visit most in the Microsoft Entra admin center and the Azure portal, such as home, the tenant overview and the user list. A user can otherwise change settings of their own account by mistake, and an attacker with a compromised user account can browse users, groups and memberships to plan privilege escalation.

The setting does not block Microsoft Graph, PowerShell or other tools, does not apply to users with an administrative role (custom roles included), and leaves other admin center pages reachable through direct links.

The test reads the setting from the Microsoft Graph beta endpoint `admin/entra/uxSetting` and passes when `restrictNonAdminAccess` is `true`. A tenant that never changed the setting returns no setting object and gets the default, **No**, which fails. The endpoint has no Microsoft Graph permission: only a signed-in Global Administrator can read it, so the test is skipped when the request is not authorized.

#### Impact

Non-administrators who own groups can no longer reach group management through the usual admin center navigation, and some self-service pages may be affected. Users can still sign in to the admin center but cannot see directory information.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Users** > **User settings**.
3. Set **Restrict access to Microsoft Entra admin center** to **Yes** and select **Save**.

#### Related links

* [Restrict member users' default permissions](https://learn.microsoft.com/entra/fundamentals/users-default-permissions#restrict-member-users-default-permissions)
* [uxSetting resource type](https://learn.microsoft.com/graph/api/resources/uxsetting?view=graph-rest-beta)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.2.4](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
