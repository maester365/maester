Measure TLS handshake properties for PQC migration planning.

The check returns one informational result for the entire configured inventory. Each endpoint contributes an observation to the report.

Set Endpoints to explicitly authorized HTTPS origins and install OpenSSL 3.5+ on the runner. The check offers three supported hybrid ML-KEM groups before X25519/P-256/P-384, then records the group and handshake signature actually negotiated. TrustedCaFile can provide a PEM bundle for private CAs. Certificate validation and hostname verification remain enabled. A classical observation is informational, not a failed control. This is one negotiated connection from this runner, not exhaustive cipher or capability enumeration; middleboxes, load-balancer nodes and client preferences can change the result.

A recognized PQ algorithm is one fact about one cryptographic layer. It does not prove end-to-end PQC readiness. Signature algorithms and TLS key exchange must be assessed separately. The Info severity excludes this inventory from security scoring.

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
