Enabled Key Vault certificate policies should define an early lifecycle action.

Only the latest enabled certificate version in each explicitly configured VaultUris entry is evaluated. Disabled versions, other vaults, secret objects and private-key material are outside the scope. The configured list is not a discovery of all vaults in the tenant. Access errors terminate the check.

Enabled latest Key Vault certificate policies define an early lifecycle action. This is lifecycle hygiene and is rated Low because a failure alone is not proof of compromise.

#### Remediation action

1. Open [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and locate the objects in the result table.
2. Configure Lifetime Action for the certificate in the Azure portal. Use AutoRenew for supported integrated issuers, or EmailContacts with maintained certificate contacts for manual renewal. An action alone does not prove delivery, CA integration or end-to-end renewal; this check only verifies an early configured trigger.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/azure/key-vault/certificates/overview-renew-certificate)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
