RSA keys shorter than 2048 bits are no longer considered safe: 1024-bit keys are within reach of well-funded attackers, and shorter ones of almost anyone. A template's minimum key size decides the shortest key a requester may use. Certificates with short keys can be broken and impersonated for as long as they are valid. Microsoft and current standards require at least 2048 bits for RSA.

This check lists published templates whose minimum RSA key size is under 2048 bits, or not set. Templates using elliptic-curve keys are left out.

#### Remediation action

1. On each template's **Cryptography** tab, set **Minimum key size** to 2048 or more. For schema version 1 templates, duplicate the template, set the size on the duplicate and publish it instead.
2. Renew certificates issued with short keys.

#### Related links

- [Microsoft Learn: Certificate templates overview](https://learn.microsoft.com/windows-server/identity/ad-cs/certificate-template-concepts)
- [ASD Information Security Manual (ISM-0476)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: weak or vulnerable certificates (vuln_certificates_vuln)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_certificates_vuln)- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
