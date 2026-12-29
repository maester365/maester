A template that lets the requester supply the subject or subject alternative name issues certificates in whatever name the requester chooses. Templates that cannot be used to sign in, or that need CA manager approval or an authorised signature, are not directly exploitable, but they still let people obtain certificates for names that are not theirs: web servers they do not run, or e-mail addresses of other people. They also become exploitable the moment their EKUs or issuance requirements are relaxed, or if a CA is missing the update for CVE-2024-49019 (`ADSEC.5008`).

This check lists such templates that principals outside Tier 0 can enroll in, other than those already reported by `ADSEC.5001`. Templates for web server certificates often need this; exclude reviewed templates with `ADSEC.Exclusions` for `ADSEC.5009`.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Where the subject can come from Active Directory, select **Build from this Active Directory information** on the **Subject Name** tab.
2. Otherwise, restrict Enroll to the people or computers who need it, and require CA certificate manager approval on the **Issuance Requirements** tab, as ASD, CISA and NSA and the ASD ISM (ISM-1948) recommend for every template that lets the requester supply a subject alternative name.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1945, ISM-1948)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
