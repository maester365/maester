Checks the AIA, CDP and Freshest CRL URLs embedded in configured public AD CS certificates.

Set CertificatePaths to issued public certificates, including a leaf certificate to exercise AIA/CDP URLs. A root CA commonly has no publication extensions. HTTP(S) uses the same bounded content validation as MT.1310. LDAP/LDAPS reads the actual base object and requested public PKI attribute through the connected AD target, using StartTLS on 389 or LDAPS on 636 and normal server certificate validation. Credentials are never forwarded to another host. Serverless LDAP URLs resolve against the pinned AD server; explicit foreign hosts, nonstandard ports, non-base scopes and non-PKI DNs cannot pass.

Issuer certificates must parse and be unexpired with the expected subject. CRLs must parse, name the expected issuer and be current. CRL signatures and base/delta pairing are outside this reachability test. A failure is Medium because unavailable revocation data weakens validation of already revoked credentials.

#### Remediation action

1. Connect-Maester to the directory server that relying parties use and configure CertificatePaths with issued public certificates.
2. Repair missing public certificate/CRL values, stale CRLs, DNS, firewall or HTTP publication errors. Maintain URLs already embedded in existing certificates.
3. For an explicitly named LDAP server, connect to that server and re-run. Do not disable TLS certificate validation to make a probe pass.
4. Validate certificate chains, CRL signatures and delta/base compatibility separately. See MT.1311 for actual OCSP requests.

#### Related links

- [RFC 5280](https://www.rfc-editor.org/rfc/rfc5280.html)
- [AD CS overview](https://learn.microsoft.com/windows-server/identity/ad-cs/active-directory-certificate-services-overview)

<!--- Results --->
%TestResult%
