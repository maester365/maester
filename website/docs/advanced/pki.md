---
title: PKI and PQC assessment
---

These native Maester 3.x preview checks extend the built-in AD CS and Azure coverage. They require explicit inventory scope; they do not discover every CA, endpoint or certificate in an organization.

| Scope | Checks | Evidence |
| --- | --- | --- |
| Published AD CS templates | AD-PKI-02–06 | Unrestricted usage, enrollment agents, SID security extension, exportable keys and validity |
| Published Enterprise CA certificates | AD-PKI-07–10 | Expiry, signatures, key strength and informational PQC inventory |
| AD CS publication endpoints | AD-PKI-11 | Actual AIA/CDP/Freshest CRL content over HTTP(S) or authenticated LDAP/LDAPS |
| DC LDAPS certificates | AD-PKI-12 | Actual served certificate on each discovered DC TCP 636 listener, with configurable key-size planning advisories |
| Azure Key Vault | MT.1302–MT.1307, MT.1312 | Latest enabled public certificates and their issuance policies |
| TLS endpoints | MT.1308 | Verified TLS 1.3 handshake, negotiated key-exchange group and handshake signature |
| Public certificate files | MT.1309–MT.1311 | Algorithm inventory, publication content and signed OCSP responses |

The existing [AD-CS-01](https://github.com/maester365/maester/pull/2804) check covers requester-supplied subjects. These checks cover separate issuance and certificate policies.

## Connect and define scope

Use PowerShell 7.4+. MT.1308, MT.1310, MT.1311 and AD-PKI-11 also require an OpenSSL 3.5+ application on PATH, or an explicit OpenSslPath. AD-PKI-12 uses .NET TLS and needs no OpenSSL application. Use public DER/PEM files, with PEM issuer/trust files for OCSP. No private keys are needed or retrieved.

Connect to Azure with `Connect-Maester -Service Azure`. Grant certificate read/list access to the configured vaults, for example Key Vault Reader with Azure RBAC. For AD CS, use the [Active Directory connection guide](./active-directory.md). LDAP publication URLs use StartTLS on port 389 or LDAPS on 636, with normal server certificate validation and the pinned directory target. Explicitly named foreign LDAP servers need a separate connection pinned to that server.

Example `maester-config.json` parameters (replace the paths and endpoints):

```json
{
  "TestSettings": [
    { "Id": "MT.1302", "Parameters": { "VaultUris": ["https://example.vault.azure.net/"], "MinimumRemainingDays": 30 } },
    { "Id": "MT.1303", "Parameters": { "VaultUris": ["https://example.vault.azure.net/"], "MinimumRsaKeyBits": 2048 } },
    { "Id": "MT.1312", "Parameters": { "VaultUris": ["https://example.vault.azure.net/"], "RecommendedRsaKeyBits": 3072 } },
    { "Id": "AD-PKI-10", "Parameters": { "RecommendedRsaKeyBits": 3072 } },
    { "Id": "AD-PKI-12", "Parameters": { "EnableLdapsInventory": true, "RecommendedRsaKeyBits": 3072, "MaximumHandshakeSeconds": 10 } },
    { "Id": "AD-PKI-11", "Parameters": { "CertificatePaths": ["/public/issued-adcs.cer"] } },
    { "Id": "MT.1308", "Parameters": { "Endpoints": ["https://service.example.test"], "TrustedCaFile": "/public/roots.pem" } },
    { "Id": "MT.1309", "Parameters": { "CertificatePaths": ["/public/certificates.pem"], "RecommendedRsaKeyBits": 3072 } },
    { "Id": "MT.1310", "Parameters": { "CertificatePaths": ["/public/issued.pem"] } },
    { "Id": "MT.1311", "Parameters": { "CertificatePaths": ["/public/issued.pem"], "IssuerCertificatePaths": ["/public/issuer.pem"], "TrustedCaFile": "/public/roots.pem" } }
  ]
}
```

Configure VaultUris separately for each selected Key Vault check, including MT.1304–MT.1307. Missing scope is reported as Skipped. A completed inventory containing no applicable objects is NotApplicable. Authentication failures, malformed evidence and unverified TLS handshakes cannot produce a passing result.

Run a selected preview check with the normal native engine:

```powershell
Invoke-Maester -IncludePreview -TestId 'MT.1309' -Config ./maester-config.json
Invoke-Maester -IncludePreview -TestId 'AD-PKI-*' -Config ./maester-config.json
```

## Interpret migration advisories

AD-PKI-10, AD-PKI-12, MT.1309 and MT.1312 have Info severity. RSA keys below RecommendedRsaKeyBits (default 3072), EC keys below RecommendedEcKeyBits (default 256) and unclassified algorithms produce an Investigate planning advisory. These organizational targets are configurable; the advisory does not declare RSA 2048 universally insecure. Info results do not affect the security score. Keep a policy minimum and a future migration target separate: a 2048-bit key can meet the configured minimum while still prompting a migration advisory.

MT.1308 measures the actual negotiated connection after offering hybrid ML-KEM groups before classical alternatives. It records classical negotiation without failing an informational control. ML-DSA or SLH-DSA certificate OIDs inventory signature algorithms; they do not establish end-to-end PQC readiness, HSM support or interoperability. Validate each application and certificate chain separately.

Microsoft documents [pure ML-DSA support in AD CS](https://learn.microsoft.com/windows-server/identity/ad-cs/ml-dsa-overview) for Windows Server 2025 with the May 2026 security update KB5087539 or later and CNG providers. Existing CAs require a separate newly installed ML-DSA hierarchy rather than in-place conversion. Microsoft lists ML-KEM and composite algorithms as planned in its [AD CS PQC overview](https://learn.microsoft.com/windows-server/identity/ad-cs/post-quantum-cryptography-overview). These checks do not attest those platform, provider or template prerequisites. Our PQ certificate/TLS lab validation used OpenSSL; the Microsoft CA lab used RSA. A Microsoft ML-DSA issuance scenario has not been live-validated by this change.

With `EnableLdapsInventory` set to true, AD-PKI-12 discovers DCs from the connected forest configuration and measures their actual LDAPS certificate keys on TCP 636, retaining one row per DC. Unreachable or untrusted listeners produce Investigate coverage gaps; a missing DC inventory is an Error. It uses platform certificate validation, sends no LDAP credentials and caches successful measurements for the run. The reported key belongs to the offered LDAPS certificate; PKINIT/Kerberos certificates, global catalog/StartTLS and TLS key exchange need separate assessment.

## Publication checks and their limits

Only run the probes against authorized URLs. CertificatePaths authorizes the AIA/CDP/OCSP URLs embedded in those files. HTTP(S) AIA/CRL requests have time and size limits, reject redirects and send no credentials. A 200 response containing HTML fails. Issuer certificates must parse, be unexpired and match the expected issuer name; CRLs must parse, match the issuer and have current thisUpdate/nextUpdate values. These checks do not verify the issuer signature path, CRL signatures or delta/base compatibility.

AD-PKI-11 supports public PKI base-scope LDAP objects in the connected forest. Unsupported hosts, scopes and multiple publication versions require investigation. MT.1310 reports LDAP URLs as unmeasured; use AD-PKI-11 for those URLs. OCSP checks send actual certificate-specific requests and require verified responder signatures and freshness. A signed revoked response demonstrates responder operation; it does not mean the leaf certificate is usable.

The template checks assess published configuration prerequisites. They do not calculate effective enrollment ACLs or prove an exploitable ESC path. Key Vault lifecycle actions assess policy configuration; they do not prove notification delivery or successful renewal.
