Cloud-only Global Administrators should have Hard Deletion Protection enabled.

This test reads the users and role-assignable groups that hold the Global Administrator role, active or PIM
eligible, and checks that each cloud-only user and each group has Hard Deletion Protection enabled in Microsoft
Entra. Users synchronized from on-premises Active Directory cannot be protected, so they are listed but do not
fail the test.

A common tenant takeover ends with the attacker deleting the other Global Administrators and then permanently
deleting them from the recycle bin, so the rightful administrators cannot be restored and cannot undo the
attacker's changes. With Hard Deletion Protection, a deleted Global Administrator cannot be permanently deleted for
seven days after it is soft deleted, which gives you time to notice and restore the account (MITRE T1485 Data
Destruction, T1531 Account Access Removal). Deleting a role-assignable group that grants the role removes the role
from all its members, so those groups are checked too.

See [Hard Deletion Protection](https://maester.dev/docs/configuration/hard-deletion-protection) for how the feature
works.

#### Remediation action:

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) as at least a **Microsoft Entra Backup Administrator**.
2. Browse to **Backup and recovery** > **Hard deletion protection**.
3. Select **Add protection** and choose **Users** or **Groups**.
4. Select the reported objects (up to 20 per operation) and review the permanent-protection warning.
5. Select **Save**.

Protection is permanent and cannot be removed once enabled. When an administrator leaves, soft delete the account:
it can be permanently deleted seven days later.

Global Administrators should be cloud-only accounts. Replace a synchronized Global Administrator with a cloud-only
account, then protect it.

#### Related links

* [Configure Hard Deletion Protection in Microsoft Entra (preview)](https://learn.microsoft.com/entra/backup/configure-hard-deletion-protection)
* [Securing privileged access for hybrid and cloud deployments in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/role-based-access-control/security-planning)

<!--- Results --->
%TestResult%
