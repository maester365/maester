Emergency access accounts should have Hard Deletion Protection enabled.

This test reads the accounts and groups in the `EmergencyAccessAccounts` setting of the Maester config and checks
that each one has Hard Deletion Protection enabled in Microsoft Entra. For a configured group, the group and every
user and nested group in it are checked. An object that is not protected, is soft deleted, or cannot be found fails the test. The
test is skipped when no emergency access accounts are configured.

Emergency access accounts are how you get back into the tenant when every other administrator is locked out. An
attacker who takes over a privileged account can delete them and then permanently delete them from the recycle
bin, so they cannot be restored. With Hard Deletion Protection, a deleted emergency access account cannot be
permanently deleted for seven days after it is soft deleted, which gives you time to notice and restore it
(MITRE T1485 Data Destruction, T1531 Account Access Removal).

See [Emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts) to configure the
accounts, and [Hard Deletion Protection](https://maester.dev/docs/configuration/hard-deletion-protection) for how
the feature works.

#### Remediation action:

Emergency access accounts should be cloud-only. Users synchronized from on-premises Active Directory cannot be
protected and show as not protected.

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) as at least a **Microsoft Entra Backup Administrator**.
2. Browse to **Backup and recovery** > **Hard deletion protection**.
3. Select **Add protection** and choose **Users** (or **Groups** for an emergency access group).
4. Select the reported objects and review the permanent-protection warning.
5. Select **Save**.

For an object with the status **Soft deleted**, restore it first from **Deleted users** or **Deleted groups**, then
protect it. For **Not found**, check the `EmergencyAccessAccounts` setting.

Protection is permanent and cannot be removed once enabled.

#### Related links

* [Configure Hard Deletion Protection in Microsoft Entra (preview)](https://learn.microsoft.com/entra/backup/configure-hard-deletion-protection)
* [Manage emergency access accounts in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access)

<!--- Results --->
%TestResult%
