Permanent deletion of directory objects should be a Conditional Access protected action.

This test checks that the `microsoft.directory/deletedItems/delete` permission, which permanently deletes users,
groups and applications from the recycle bin, has a Conditional Access authentication context, and that at least
one enabled Conditional Access policy that targets that authentication context applies to all users or to the Global
Administrator role. A policy that is off, in report-only mode, scoped to selected users or groups, or that
excludes the Global Administrator role does not count, because an administrator outside it is not prompted.

The test checks Global Administrators only. It does not check whether the policy also covers other admin roles that
can permanently delete objects, or whether it excludes individual users or groups.

A soft-deleted object can be restored for 30 days. Once it is permanently deleted, neither you nor Microsoft can
restore it. An attacker who takes over an administrator account can permanently delete accounts, groups and
applications to destroy them and hide their tracks (MITRE T1485 Data Destruction). With a protected action, the
administrator must satisfy a Conditional Access policy, such as phishing-resistant multifactor authentication from a
compliant device, at the moment they permanently delete an object, even when their session already passed sign-in.

This complements Hard Deletion Protection (MT.1276, MT.1291 and MT.1292). Hard Deletion Protection blocks permanent
deletion of a few selected objects for seven days; the protected action covers every object and has no time limit.

#### Remediation action:

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) as at least a **Conditional Access Administrator**.
2. Browse to **Entra ID** > **Conditional Access** > **Authentication context** and create an authentication context, with **Publish to apps** selected.
3. Create a Conditional Access policy that targets the authentication context, applies to **All users** (or at least the Global Administrator role) and requires strong controls, for example phishing-resistant authentication strength. Exclude an emergency access account, and set the policy to **On**.
4. Browse to **Entra ID** > **Roles & admins** > **Protected actions** and select **Add protected actions**.
5. Select the authentication context, select the **microsoft.directory/deletedItems/delete** permission, and select **Save**.

Test the experience before you rely on it. Some tools, such as Azure PowerShell, cannot satisfy a protected action
prompt.

#### Related links

* [What are protected actions in Microsoft Entra ID?](https://learn.microsoft.com/entra/identity/role-based-access-control/protected-actions-overview)
* [Add, test, or remove protected actions](https://learn.microsoft.com/entra/identity/role-based-access-control/protected-actions-add)

<!--- Results --->
%TestResult%
