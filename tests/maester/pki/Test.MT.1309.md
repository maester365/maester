Inventory certificate public keys and signature OIDs for PQC migration planning.

Set CertificatePaths to public DER/PEM certificates. PEM bundles are supported. The report classifies recognized RSA, EC and EdDSA OIDs as classical and standardized ML-DSA/SLH-DSA OIDs separately. Unknown OIDs remain unclassified. No trust-store import, private-key read or certificate validation is performed; this is cryptographic inventory only.

A recognized PQ algorithm is one fact about one cryptographic layer. It does not prove end-to-end PQC readiness. Signature algorithms and TLS key exchange must be assessed separately. The Info severity excludes this inventory from security scoring.

RSA and EC key sizes below RecommendedRsaKeyBits (default 3072) or RecommendedEcKeyBits (default 256) generate a yellow Investigate planning advisory at Info severity. Unknown algorithms also request review. These configurable targets are migration goals; they do not reclassify RSA 2048 as a universally broken security control. The advisory is excluded from security scoring.

#### Remediation action

1. Record the observed algorithms and the systems that consume each certificate or endpoint.
2. Identify long-lived sensitive data and dependencies that require a migration plan. Validate replacement algorithms with clients, certificate-chain validators, HSMs and vendors in an isolated lab.
3. Re-run the inventory after a change. Do not replace a production PKI hierarchy based only on an OID classification.

#### Related links

- [NIST PQC standards](https://csrc.nist.gov/projects/post-quantum-cryptography/post-quantum-cryptography-standardization)
- [NIST algorithm OIDs](https://csrc.nist.gov/projects/computer-security-objects-register/algorithm-registration)
- [OpenSSL hybrid TLS groups](https://docs.openssl.org/3.5/man3/SSL_CONF_cmd/)
- [Microsoft AD CS PQC overview](https://learn.microsoft.com/windows-server/identity/ad-cs/post-quantum-cryptography-overview)

<!--- Results --->
%TestResult%
