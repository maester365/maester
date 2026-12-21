A certificate with the Any Purpose EKU, or with no EKU at all, can be used for anything: signing in, signing code, or acting as an enrollment agent that requests certificates on behalf of other users (see `ADSEC.5003`). A certificate with no EKU can even act as a subordinate CA certificate, signing new certificates; these are not trusted for sign-in unless the CA is in the NTAuth store, but are trusted for other uses. This is the attack known as ESC2.

This check lists published templates with the Any Purpose EKU or no EKU that principals outside Tier 0 can enroll in without CA manager approval or an authorised signature. The built-in Subordinate Certification Authority template has no EKU and is normally enrollable by Tier 0 only.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. On each template's **Extensions** tab, replace Any Purpose (or the empty list) with the EKUs the certificates are actually used for.
2. If that is not possible, restrict Enroll to a dedicated group on the **Security** tab, or require CA certificate manager approval.
3. Remove templates nobody uses from the CAs.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1946)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
