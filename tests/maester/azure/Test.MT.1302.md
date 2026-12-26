Enabled Key Vault certificates should be currently valid with renewal time remaining.

Only the latest enabled certificate version in each explicitly configured VaultUris entry is evaluated. Disabled versions, other vaults, secret objects and private-key material are outside the scope. The configured list is not a discovery of all vaults in the tenant. Access errors terminate the check.

Enabled latest Key Vault certificate versions have renewal time remaining. This is lifecycle hygiene and is rated Low because a failure alone is not proof of compromise.

#### Remediation action

1. Open [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and locate the objects in the result table.
2. In the Azure portal, open the listed Key Vault and Certificates. Renew or replace the certificate, deploy its new version to the workload, and verify service health. Configure a renewal or notification policy appropriate to the certificate lifecycle.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/azure/key-vault/certificates/secure-certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
