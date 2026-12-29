A certificate template is open to the attack known as ESC1 when all of these hold: the requester may supply the subject or subject alternative name of the certificate, the certificate can be used to sign in (Client Authentication, PKINIT, Smart Card Logon, Any Purpose, or no EKU), no CA manager approval or authorised signature is needed, and ordinary principals may enroll. Anyone who can enroll then requests a certificate naming a Domain Admin and signs in as them with Kerberos (PKINIT). Changing the victim's password does not stop it: the certificate stays valid until it expires or is revoked.

This check lists published templates that meet these conditions and the principals outside Tier 0 that can enroll in them.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

For each template listed, in the Certificate Templates console (`certtmpl.msc`), do one or more of the following:

1. On the **Subject Name** tab, select **Build from this Active Directory information**, so the subject comes from the requester's account.
2. If the requester really needs to supply the subject (web server certificates, for example), remove the authentication EKUs on the **Extensions** tab, or require **CA certificate manager approval** on the **Issuance Requirements** tab.
3. On the **Security** tab, remove Enroll and Autoenroll from broad groups such as Domain Users, Domain Computers and Authenticated Users; grant them to a dedicated group.
4. If the template is not needed, remove it from every CA (Certification Authority console, Certificate Templates, Delete).

Then review the certificates already issued from the template (Issued Certificates in the CA console) for subjects that differ from the requester, and revoke any that cannot be explained.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1945)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: enrollment on templates that let the requester name the subject (vuln_adcs_template_auth_enroll_with_name)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_adcs_template_auth_enroll_with_name)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
