Enabled Key Vault certificate policies should prevent private-key export.

Only the latest enabled certificate version in each explicitly configured VaultUris entry is evaluated. Disabled versions, other vaults, secret objects and private-key material are outside the scope. The configured list is not a discovery of all vaults in the tenant. Access errors terminate the check.

Enabled latest Key Vault certificate policies disable private-key export. This is a defence-in-depth control; a failure does not demonstrate an exploited key or an effective privilege-escalation path.

#### Remediation action

1. Open [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and locate the objects in the result table.
2. For workloads that can use Key Vault signing operations, set the certificate issuance policy to nonexportable and issue a new key. Workloads that must download a PFX need an explicit exception; this hardening check is not suitable for those workloads. The policy describes issuance and does not prove an old private key was never exported.
3. Re-run the test after collecting a new Maester session snapshot. Pilot changes before replacing keys or templates used in production.

#### Related links

- [Microsoft guidance](https://learn.microsoft.com/azure/key-vault/certificates/secure-certificates)
- [Maester test parameters](https://maester.dev/docs/configuration/run-configuration)

<!--- Results --->
%TestResult%
