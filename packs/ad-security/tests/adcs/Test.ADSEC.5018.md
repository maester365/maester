A CA records what it does in the Security log only for the categories its audit filter turns on, and none is on by default. Without them there is no record of who requested and received a certificate (events 4886 and 4887), of changes to the CA's permissions, configuration or templates, or of backups of its database and key, so the abuse of a vulnerable template (ESC1 and the like) or the theft of the CA's key can go unseen. ASD, CISA and NSA ask for every option on the CA's Auditing tab to be enabled, and the ASD ISM asks for certificate enrolment events and AD CS configuration changes to be logged centrally (ISM-2132, ISM-1830).

This check reads each CA's `AuditFilter` and lists CAs where it is not 127, with the categories left out. The events are written only if the CA server's own audit policy also turns on the **Audit Certification Services** subcategory (success and failure), which this check does not read. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. On each CA listed, turn on every category and restart the service (or tick every box on the **Auditing** tab of the CA's properties):
   ```powershell
   certutil -config "<server>\<CA name>" -setreg CA\AuditFilter 127
   Restart-Service CertSvc
   ```
2. In a GPO that applies to the CA servers, set **Advanced Audit Policy Configuration > Object Access > Audit Certification Services** to Success and Failure.
3. Collect the CA servers' Security logs centrally and alert on unexpected certificate requests and CA changes.

#### Related links

- [Microsoft Learn: Audit Certification Services](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/auditing/audit-certification-services)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1830, ISM-2132)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Disable or Modify Tools: Disable or Modify Windows Event Log (T1685.001)](https://attack.mitre.org/techniques/T1685/001/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
