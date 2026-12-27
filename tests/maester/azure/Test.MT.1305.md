Enabled Key Vault certificate policies should generate a new key on renewal.

Only the latest enabled certificate version in each explicitly configured VaultUris entry is evaluated. Disabled versions, other vaults, secret objects and private-key material are outside the scope. The configured list is not a discovery of all vaults in the tenant. Access errors terminate the check.

Enabled latest Key Vault certificate policies rotate keys on renewal. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and locate the objects in the result table.
2. In Key Vault > Certificates > the listed certificate > Issuance Policy, disable Reuse Key on Renewal and validate a renewal with the consuming workload. Update pinned public keys where required. The check inspects policy; it does not prove that a historical renewal generated a new key.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/azure/key-vault/certificates/secure-certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
