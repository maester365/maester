Soft delete ensures that backup items and recovery points are retained for a period after deletion. This protects against accidental or malicious deletion of backups.

Ensure that all Recovery Services Vaults across all subscriptions have soft delete enabled.

The check reads `softDeleteFeatureState` and accepts `Enabled` and `AlwaysON`. Enhanced security and vault immutability are separate settings. A vault whose configuration can't be read is not counted as compliant: the test fails and lists it under **Could not check**, or is skipped when no vault could be read. When the subscriptions it can read hold no vault at all, the test is skipped as not applicable rather than passed.

### Remediation action

To enable soft delete on a Recovery Services Vault:

1. Go to the [Azure portal](https://portal.azure.com).
2. Navigate to **Recovery Services Vaults**
3. Select the vault and go to **Properties**
4. Under **Soft Delete**, ensure it is set to **Enabled**

Note: New vaults typically have soft delete enabled by default.

### Related links

* [Soft delete for Recovery Services vaults](https://learn.microsoft.com/azure/backup/backup-azure-security-feature-cloud)

<!--- Results --->
%TestResult%
