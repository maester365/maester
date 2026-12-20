Inventory the certificates actually offered by domain controller LDAPS listeners and compare their public keys with configurable organizational migration targets.

Set `EnableLdapsInventory` to `true` in the test parameters to allow outbound connections. The check discovers DCs from the connected forest configuration, then performs an unauthenticated TLS handshake to each distinct DC DNS name on TCP 636. It sends no LDAP bind credentials or client certificate. Hostname, expiry and platform certificate-chain validation remain enabled, independently of any AD connection skip-certificate option. The runner must trust the issuing chain and be able to reach every discovered DC. Discovery and successful measurements use the run snapshot cache; start a fresh run after changing certificates.

RSA below RecommendedRsaKeyBits (default 3072), EC below RecommendedEcKeyBits (default 256), unknown algorithms, unreachable DCs and rejected TLS certificates produce a yellow Investigate result. Per-DC rows preserve successful measurements alongside gaps. Missing DC inventory is an Error, not an empty successful assessment. This Info advisory does not affect scoring and does not declare RSA 2048 universally insecure. EC key lengths are compared against their own target, not against the RSA target.

The report records DC identity, negotiated TLS protocol, algorithm, key length, public-key OID, thumbprint and expiry. It assesses the certificate selected by the listener, not merely certificates installed in a store or minimum sizes in an issuance template. It does not assess PKINIT/Kerberos certificates, service-account keys, revocation availability, StartTLS, global catalog listeners, cipher strength or PQC key exchange. No WinRM or remote certificate-store access is required. Discovery covers the connected forest configuration, not trusted external forests; stale DC objects remain visible as coverage gaps.

#### Remediation action

1. Review the listed DC and its actually served certificate thumbprint. Open Certificates for the computer account and the NTDS service personal store; inspect which certificate AD DS selects.
2. Agree on migration targets and configure RecommendedRsaKeyBits/RecommendedEcKeyBits. For example, retain a 3072-bit RSA target to flag 2048-bit certificates for planned renewal.
3. Issue an appropriate replacement certificate with the DC DNS name and Server Authentication EKU. Install its chain, ensure AD DS uses it, and test relying-party compatibility before removing an old certificate.
4. For an unmeasured DC, repair DNS/routing/firewall/trust or investigate a stale directory object. Keep TLS validation enabled. Re-run from the client network after changes.
5. Verify PKINIT and other certificate uses separately; an LDAPS result does not attest all DC cryptography.

#### Related links

- [Configure certificates for LDAP over SSL in AD DS](https://learn.microsoft.com/windows-server/identity/ad-ds/configure-ldap-signing-certificates)
- [Enable LDAP over SSL and certificate selection](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/enable-ldap-over-ssl-3rd-certification-authority)
- [SslStream server authentication](https://learn.microsoft.com/dotnet/api/system.net.security.sslstream.authenticateasclientasync)

<!--- Results --->
%TestResult%
