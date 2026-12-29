The certificate web enrollment pages (`/certsrv`) and the Certificate Enrollment Web Service accept Windows authentication, including NTLM. If they accept plain HTTP, or HTTPS without *extended protection for authentication* (channel binding), an attacker can make a computer authenticate to them (for example a domain controller, through the Print Spooler or other coercion methods) and relay that authentication to request a certificate in the computer's name. A domain controller's certificate gives control of the domain. This attack (ESC8) is one of the most common ways domains are taken over.

This check reads, for each enterprise CA, the enrollment web service addresses published in the directory (`msPKI-Enrollment-Servers`) and lists those over HTTP. It also looks for the web enrollment pages on the CA server and, if they are installed, reads IIS's `applicationHost.config` over the server's administrative share: the pages must require SSL and extended protection must be **Require**. Settings not written for `/certsrv` take IIS's defaults, which allow HTTP and do not check channel binding. Web enrollment installed on a server other than a CA is not found. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Remove the web enrollment role service if it is not needed (`Uninstall-AdcsWebEnrollment`).
2. Otherwise, in IIS Manager on the CA server, for the **CertSrv** application (and **CertificateEnrollmentWebService** endpoints): require SSL, and set **Windows Authentication > Advanced Settings > Extended Protection** to **Required**. Remove the HTTP binding if nothing else needs it.
3. Republish enrollment web service addresses as HTTPS only.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-2130)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [Microsoft Support: KB5005413 Mitigating NTLM relay attacks on AD CS](https://support.microsoft.com/topic/kb5005413-mitigating-ntlm-relay-attacks-on-active-directory-certificate-services-ad-cs-3612b773-4043-4aa9-b23d-b87910cd3429)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Adversary-in-the-Middle: Name Resolution Poisoning and SMB Relay (T1557.001)](https://attack.mitre.org/techniques/T1557/001/)

<!--- Results --->
%TestResult%
