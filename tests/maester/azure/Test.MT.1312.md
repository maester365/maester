Inventories algorithms and key sizes of the latest enabled certificates in explicitly configured Azure Key Vaults for PQC migration planning.

Set VaultUris to define the assessment scope. Public certificate and issuance-policy reads use the same context-scoped snapshot as MT.1302–MT.1307; no private keys or secrets are downloaded. RSA keys below RecommendedRsaKeyBits (default 3072), EC keys below RecommendedEcKeyBits (default 256), and unclassified algorithms produce a yellow Investigate planning advisory at Info severity. These organizational targets do not mean RSA 2048 is universally broken. Info advisories do not affect the security score.

Public-key and certificate-signature OIDs are classified separately. Neither key size nor a PQ OID establishes TLS key-exchange capability, HSM support or application interoperability.

#### Remediation action

1. Open the listed certificates in [Azure Key Vault](https://portal.azure.com/#browse/Microsoft.KeyVault%2Fvaults) and record their consumers and renewal dates.
2. Agree on organization-specific cryptographic targets, then configure RecommendedRsaKeyBits and RecommendedEcKeyBits accordingly.
3. Plan replacement during controlled renewal. Test compatibility before changing key size, algorithms or certificate chains.
4. Evaluate transport key exchange separately with MT.1308 and validate application/HSM capabilities in a lab.

#### Related links

- [Azure Key Vault certificate security](https://learn.microsoft.com/azure/key-vault/certificates/secure-certificates)
- [NIST PQC migration](https://csrc.nist.gov/projects/post-quantum-cryptography)
- [NIST algorithm identifiers](https://csrc.nist.gov/projects/computer-security-objects-register/algorithm-registration)

<!--- Results --->
%TestResult%
