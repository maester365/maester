On schema version 1 templates, a CA without the November 2024 security update (CVE-2024-49019) accepts application policies supplied in the request and copies them into the certificate. If the requester may also supply the subject, they can request a certificate for a Domain Admin with the Client Authentication policy, from a template meant only for web servers, and sign in with it. This is the attack known as ESC15. The built-in Web Server template is of this kind; it is safe as long as only Tier 0 principals can enroll.

This check lists published schema version 1 templates that let the requester supply the subject and can be enrolled in by principals outside Tier 0 without approval. It cannot see whether the CAs have the update; even with it, letting ordinary users supply the subject is a risk (`ADSEC.5009`).Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Install the November 2024 (or later) security updates on every CA.
2. Replace each schema version 1 template with a duplicate (a later schema version) and publish that instead; restrict Enroll on it to the computers or people who need it.
3. Remove Enroll from broad groups such as Domain Computers or Authenticated Users on the template, or require CA certificate manager approval.

#### Related links

- [Microsoft Security Response Center: CVE-2024-49019](https://msrc.microsoft.com/update-guide/vulnerability/CVE-2024-49019)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1945)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
