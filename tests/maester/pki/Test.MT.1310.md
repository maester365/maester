Check the publication URLs embedded in configured public certificates.

The check extracts caIssuers AIA, CDP and Freshest CRL URLs from each certificate, then performs bounded HTTP(S) GETs without authentication or redirects. DER and PEM issuer certificates must be unexpired and have the expected subject. CRLs must parse, name the expected issuer, and have thisUpdate <= now < nextUpdate. A 200 response containing HTML fails. CRL signatures and delta/base pairing are not validated by this check. LDAP and other schemes are explicitly unmeasured: they prevent a passed conclusion and require an authenticated directory-capable runner. AIA issuer signature-path validation is outside this reachability check.

The measurement is from this runner and its network. Proxy, DNS and firewall rules can affect reachability. A certificate without the relevant extensions is NotApplicable; missing local configuration is Skipped. This is a defence-in-depth availability control, rated Medium because unavailable revocation publication can weaken validation of already revoked credentials.

#### Remediation action

1. Review the result URLs and repair DNS, routing, firewall or publication-service errors. Test from the network used by the relying parties.
2. For AIA/CDP, publish the correct CA certificate and current base/delta CRLs at the URLs already embedded in issued certificates. Changing only a new issuance template does not repair old certificate URLs.
3. For OCSP, configure the correct issuing CA, delegated responder certificate, trusted chain and current revocation information. Re-run the actual OCSP request after repairing the service.
4. Validate chain building, CRL signatures and delta/base compatibility separately; a publication reachability result is not end-to-end trust validation.

#### Related links

- [RFC 5280 certificate and CRL profile](https://www.rfc-editor.org/rfc/rfc5280.html)
- [OpenSSL OCSP request and verification](https://docs.openssl.org/3.5/man1/openssl-ocsp/)
- [AD CS overview](https://learn.microsoft.com/windows-server/identity/ad-cs/active-directory-certificate-services-overview)

<!--- Results --->
%TestResult%
