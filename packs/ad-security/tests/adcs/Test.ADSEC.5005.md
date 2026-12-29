Active Directory Certificate Services keeps its forest-wide configuration in `CN=Public Key Services,CN=Services,CN=Configuration`: the list of templates each CA publishes, the CA certificates trusted for sign-in (NTAuthCertificates), the containers where templates and issuance policies are created, and more. Whoever controls these objects, or the CA server's computer account, can make the forest trust a CA of their own, publish a vulnerable template, or take over the CA and issue any certificate. This is the attack known as ESC5.

This check reads the permissions of every object in Public Key Services except individual templates (`ADSEC.5004`) and issuance policies, and of each enterprise CA's computer account. It lists principals outside Tier 0 with full control, permission or owner rights, write access to all properties, to `cACertificate`, `certificateTemplates` or `dNSHostName`, the right to create templates, CAs or policies, and ownership. On CA computer accounts it also counts the rights that allow account takeover, such as password reset and writing `msDS-KeyCredentialLink`. The CA computer accounts themselves and Cert Publishers are expected to have rights on the configuration objects.Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Remove the unexpected entries with ADSI Edit (Configuration partition, Services, Public Key Services) or `dsacls`.
2. Treat the CA servers as Tier 0: remove delegations on their computer accounts and their OU, and limit who can sign in to them.
3. Check the NTAuthCertificates store (`certutil -viewstore "ldap:///CN=NTAuthCertificates,CN=Public Key Services,CN=Services,CN=Configuration,<forest DN>?cACertificate"`) for certificates nobody recognises.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1927)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: dangerous permissions on certificate containers (vuln_adcs_control)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_adcs_control)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
