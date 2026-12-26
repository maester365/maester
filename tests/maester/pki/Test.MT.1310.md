Check the AIA and CRL publication URLs embedded in configured public certificates.

The input is a set of public certificate files from any issuer. Each result identifies the URL that served the content. The check runs without a directory connection. Only supply trusted files whose publication URLs you are authorized to contact.

The check extracts caIssuers AIA, CDP and Freshest CRL URLs from each certificate, then performs bounded HTTP(S) GETs without authentication or redirects. DER and PEM issuer certificates must be unexpired and have the expected subject. CRLs must parse, name the expected issuer, and have `thisUpdate <= now < nextUpdate`. A 200 response containing HTML fails. CRL signatures and delta/base pairing are not validated by this check. Unmeasured URLs prevent a passing result. For LDAP publication in Active Directory, see AD-PKI-11. AIA issuer signature-path validation is outside this reachability check.

The measurement is from this runner and its network. Proxy, DNS and firewall rules can affect reachability. A certificate without the relevant extensions is NotApplicable; missing local configuration is Skipped. This is a defence-in-depth availability control, rated Medium because unavailable revocation publication can weaken validation of already revoked credentials.

#### Remediation action

1. Review the result URLs and repair DNS, routing, firewall or publication-service errors. Test from the network used by the relying parties.
2. For AIA/CDP, publish the correct CA certificate and current base/delta CRLs at the URLs already embedded in issued certificates. Changing only a new issuance template does not repair old certificate URLs.
3. Validate issuer paths, CRL signatures and delta/base compatibility separately. Use MT.1311 to check OCSP responders.

#### Related links

- [RFC 5280 certificate and CRL profile](https://www.rfc-editor.org/rfc/rfc5280.html)

<!--- Results --->
%TestResult%
