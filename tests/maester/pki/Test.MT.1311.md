Check whether each OCSP responder listed in a public certificate returns a signed, current status.

This check works with public and private issuers across PKI providers. It requires no directory connection. Each result identifies a responder URL. When a responder is unavailable, relying parties may be unable to reject a stolen certificate that its issuer has revoked.

Set CertificatePaths, IssuerCertificatePaths and TrustedCaFile. Supply the issuer certificates and trust bundle in PEM format. Use only trusted certificate files whose embedded responder URLs you are authorized to contact. The runner sends certificate-specific OCSP requests and verifies the response signature and freshness with OpenSSL.

A verified good or revoked status confirms that the responder works. A revoked certificate remains unusable. An unknown status, an untrusted response, a timeout or malformed content prevents a passing result. The check skips missing configuration. Certificates without an OCSP URL are outside its scope.

#### Remediation action

1. Check DNS, routing, proxy settings and responder availability from the network where relying parties validate certificates.
2. Ask the issuer or responder operator to verify the delegated signing certificate, trust chain and current revocation data.
3. Confirm that the configured issuer and trust bundle match the certificate. Repeat the check and investigate any revoked certificate separately.

#### Related links

- [RFC 6960 Online Certificate Status Protocol](https://www.rfc-editor.org/rfc/rfc6960.html)
- [OpenSSL OCSP request and verification](https://docs.openssl.org/3.5/man1/openssl-ocsp/)

<!--- Results --->
%TestResult%
