Whoever can change a published certificate template can make it vulnerable: let the requester supply the subject, add the Client Authentication EKU, remove manager approval and grant themselves Enroll, then request a certificate as a Domain Admin. This is the attack known as ESC4. The rights that allow it are full control, changing permissions or owner, writing all properties, writing the template's name, enrollment, signature, EKU or policy attributes, and ownership.

This check lists principals outside Tier 0 with those rights on published templates. The CA computer accounts and Cert Publishers are left out.Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Remove the unexpected entries on each template's **Security** tab (Certificate Templates console), keeping Read and Enroll for the groups that need to enroll.
2. Make Enterprise Admins or Domain Admins the owner of templates owned by other accounts (Security, Advanced, Owner).
3. Check the template's current settings against `ADSEC.5001` to `ADSEC.5003`: it may already have been changed.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1946)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: dangerous permissions on certificate templates (vuln_adcs_template_control)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_adcs_template_control)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
