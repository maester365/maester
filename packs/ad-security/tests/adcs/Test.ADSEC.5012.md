With the policy module flag `EDITF_ATTRIBUTESUBJECTALTNAME2` on, a CA takes a subject alternative name from a request's attributes (`san:upn=...`), for **every** template, whatever the template says. Anyone who can enroll for any template that allows client authentication, including the default User template, can then ask for a certificate naming any account, such as a domain administrator, and sign in as it. The flag is sometimes turned on by old deployment guides to make web server certificates easier to request.

This check reads the active policy module's `EditFlags` of each CA. On domain controllers that enforce strong certificate mapping (full enforcement under KB5014754) a forged name alone is no longer enough, but the flag should still be off. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. On each CA listed, turn the flag off and restart the service:
   ```powershell
   certutil -config "<server>\<CA name>" -setreg policy\EditFlags -EDITF_ATTRIBUTESUBJECTALTNAME2
   Restart-Service CertSvc
   ```
2. Issue certificates that need extra names from a template that lets the requester supply the subject, limited to the people who need it (see `ADSEC.5009`).
3. Review certificates issued while the flag was on for subject alternative names that do not match the requester.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1944)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [Microsoft Support: KB5014754 Certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
