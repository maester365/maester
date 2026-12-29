Every certificate a CA issues is only as strong as the CA's own certificate. An RSA key under 2048 bits can be factored, and MD5 or SHA-1 signatures allow forged certificates through collisions; either lets an attacker create certificates the forest trusts. Certificates in the NTAuth store are trusted to issue sign-in certificates for any account, so a weak one there is especially dangerous.

Certificates that Group Policy adds to computers' trusted root or intermediate stores are trusted by every computer the GPO applies to, and need the same scrutiny.

This check reads the current certificate of each enterprise CA, every certificate in the NTAuth store, and the certificates GPOs deploy through Public Key Policies to the trusted root and intermediate CA stores (in each GPO's `Machine\Registry.pol`, read from SYSVOL). Other stores are left out: the EFS recovery agent certificate the domain creates by default is not a CA certificate, and certificates in the Untrusted store are distrusted on purpose. It lists those with an RSA key under 2048 bits, an RSA public exponent below 65537, an RSA key made by the vulnerable Infineon library (ROCA, CVE-2017-15361), a DSA key, an elliptic-curve key under 256 bits, or an MD2, MD4, MD5, SHA-0 or SHA-1 signature. GPOs whose files cannot be read are named in a note.

#### Remediation action

1. Renew each weak CA with a new key of at least 2048 bits (RSA) and a SHA-256 or stronger signature, and reissue the certificates it issued.
2. Remove weak certificates from the GPOs that deploy them (Computer Configuration, Windows Settings, Security Settings, Public Key Policies), after replacing any CA that still needs to be trusted.
3. Remove certificates of CAs that are retired or no longer trusted from the NTAuth store (`certutil -viewdelstore "ldap:///CN=NTAuthCertificates,CN=Public Key Services,CN=Services,CN=Configuration,<forest DN>?cACertificate"`).

#### Related links

- [Microsoft Learn: Certificate templates overview](https://learn.microsoft.com/windows-server/identity/ad-cs/certificate-template-concepts)
- [ASD Information Security Manual (ISM-0476)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: weak or vulnerable certificates (vuln_certificates_vuln)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_certificates_vuln)- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
