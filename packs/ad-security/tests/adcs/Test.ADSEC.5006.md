Since the May 2022 updates (KB5014754), CAs add a security extension holding the requester's SID to each certificate, and domain controllers use it to map the certificate strongly to its account. A template with the `CT_FLAG_NO_SECURITY_EXTENSION` flag leaves it out, so domain controllers fall back to the weaker mapping by user principal name or DNS name. Someone who can change another account's `userPrincipalName` can then set it to a Domain Admin's name, enroll as that account, restore the name and sign in as the Domain Admin. This is the attack known as ESC9; it works while domain controllers are not in full enforcement mode.

This check lists published authentication templates with the flag that principals outside Tier 0 can enroll in without approval.Only templates published by an enterprise CA are considered: an unpublished template cannot be used. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to enroll and are not counted. Enrollment also needs the Enroll permission on the CA itself, which is kept on the CA server and not checked here.

#### Remediation action

1. Remove the flag from each template:
   ```powershell
   certutil -dstemplate <template name> msPKI-Enrollment-Flag -0x80000
   ```
2. Put domain controllers in full enforcement mode for certificate mapping (`StrongCertificateBindingEnforcement` = 2), as KB5014754 describes.
3. Review who can write `userPrincipalName` on accounts that can enroll (`ADSEC.4009`).

#### Related links


- [Microsoft Support: KB5014754 Certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
