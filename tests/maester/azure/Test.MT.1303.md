Enabled Key Vault certificates should use strong public keys.

Only the latest enabled certificate version in each explicitly configured VaultUris entry is evaluated. Disabled versions, other vaults, secret objects and private-key material are outside the scope. The configured list is not a discovery of all vaults in the tenant. Access errors terminate the check.

Enabled latest Key Vault certificate versions use strong public keys. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and locate the objects in the result table.
2. In the Azure portal, open Key Vault > Certificates > the listed certificate > Issuance Policy. Select an approved RSA or elliptic-curve key size, issue a replacement, and validate all consuming applications. The check evaluates the issued public certificate, rather than trusting policy metadata alone.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/azure/key-vault/certificates/secure-certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
