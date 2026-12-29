An enrollment agent certificate (Certificate Request Agent EKU) lets its holder request certificates on behalf of other users: it is meant for smart card issuing staff. Anyone who obtains one can request a sign-in certificate for a Domain Admin from any template that accepts agent requests, and sign in as them. This is the attack known as ESC3. Templates of schema version 1 (such as the built-in User template) accept requests from any enrollment agent; later templates accept them when they require one authorised signature with the Certificate Request Agent policy.

This check lists published templates that issue enrollment agent certificates to principals outside Tier 0 without approval, when at least one published authentication template accepts agent requests and has enrollees outside Tier 0. "Accepted by" lists those templates. Enrollment agent restrictions configured on the CA can limit who an agent may enroll for; they are kept on the CA server and not checked here.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Restrict Enroll on Certificate Request Agent templates to the staff who issue smart cards, or require CA certificate manager approval for them.
2. On each CA, configure enrollment agent restrictions (Certification Authority console, CA properties, **Enrollment Agents** tab) so agents can enroll only for the users and templates they need.
3. Replace schema version 1 authentication templates with duplicates of a later version that do not accept agent requests, or remove them from the CAs if unused.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1946)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
