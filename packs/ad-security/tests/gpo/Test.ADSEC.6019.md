The events that reveal most attacks on Active Directory are written by domain controllers, and only for the audit subcategories turned on. Without **Kerberos Service Ticket Operations** there is no event 4769 to spot Kerberoasting; without **Directory Service Changes**, no 5136 when an attacker adds a permission or a shadow credential; without **Directory Service Access**, no 4662 for reads and changes of sensitive objects, which Microsoft Defender for Identity (MDI) relies on for several detections. ASD, CISA and NSA list these events as the ones to collect from domain controllers, and the ASD ISM asks for security-relevant events of domain controllers to be logged centrally (ISM-1830).

#### How the check decides

1. It finds the GPOs that apply to domain controllers: those linked to the domain and to the Domain Controllers OU, in Group Policy precedence order (enforced links first, then link order; the domain's links are skipped if the OU blocks inheritance; disabled links and GPOs whose computer settings are turned off are ignored).
2. For each subcategory below, the setting that applies is the one in the advanced audit policy (`audit.csv`) of the GPO with the highest precedence that sets it. If no GPO sets it, it counts as not audited.
3. The subcategory passes only if the setting that applies includes every part required. The requirement is the stricter of the CIS Microsoft Windows Server 2025 Benchmark (DC profile) and MDI's required auditing for domain controllers; where they differ, the source column says which part each asks for.
4. **Audit: Force audit policy subcategory settings to override audit policy category settings** (`SCENoApplyLegacyAuditPolicy`, in the GPO's security template) is read the same way and must be set to Enabled by Group Policy, as CIS requires. Without it, the old audit categories (**Local Policies > Audit Policy**) can override the subcategories.

| Subcategory | Required | CIS | MDI |
| --- | --- | --- | --- |
| Credential Validation | Success and Failure | 17.1.1: Success and Failure | Success and Failure |
| Kerberos Authentication Service | Success and Failure | 17.1.2: Success and Failure | not required |
| Kerberos Service Ticket Operations | Success and Failure | 17.1.3: Success and Failure | not required |
| Computer Account Management | Success and Failure | 17.2.2: include Success | Success and Failure |
| Distribution Group Management | Success and Failure | 17.2.3: include Success | Success and Failure |
| Other Account Management Events | include Success | 17.2.4: include Success | not required |
| Security Group Management | Success and Failure | 17.2.5: include Success | Success and Failure |
| User Account Management | Success and Failure | 17.2.6: Success and Failure | Success and Failure |
| Directory Service Access | Success and Failure | 17.4.1: include Failure | Success and Failure |
| Directory Service Changes | Success and Failure | 17.4.2: include Success | Success and Failure |
| Security System Extension | Success and Failure | 17.9.4: include Success | Success and Failure |

MDI asks for Failure on some subcategories that write no failure events today (Computer Account Management, Security Group Management, Security System Extension); it is required here anyway, as MDI does, so that the events are written if Windows adds them.

What the check does not see: auditing turned on by hand (`auditpol`), by a GPO linked to a site, or through the old audit categories, all reported as not set; and the audit entries (SACLs) MDI also needs on the domain object, the configuration partition and the AD FS container, without which events 4662 and 5136 are not written for those objects. The other subcategories CIS asks of every server are not checked. NTLM auditing is `ADSEC.7037`; AD CS auditing on CA servers is `ADSEC.5018`. If a GPO's files cannot be read and nothing else is found, the result is Investigate.

#### Remediation action

1. In a GPO linked to the Domain Controllers OU (the Default Domain Controllers Policy, or a dedicated audit GPO), under **Computer Configuration > Policies > Windows Settings > Security Settings > Advanced Audit Policy Configuration > Audit Policies**, set each subcategory listed as the Required column shows.
2. In the same GPO, under **Security Settings > Local Policies > Security Options**, set **Audit: Force audit policy subcategory settings (Windows Vista or later) to override audit policy category settings** to Enabled.
3. If you use MDI, add the domain object auditing entries it documents, or turn on its automatic Windows auditing configuration.
4. Make the Security log large enough for the extra events, and collect it centrally.

#### Related links

- [Microsoft Learn: Configure Windows event auditing for Microsoft Defender for Identity](https://learn.microsoft.com/defender-for-identity/deploy/configure-windows-event-collection)
- [Microsoft Learn: Advanced security audit policy settings](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/auditing/advanced-security-audit-policy-settings)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1830)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.2.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.1.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.1.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.1.3)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.2.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.2.3)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.2.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.2.5)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.2.6)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.4.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.4.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (17.9.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Disable or Modify Tools: Disable or Modify Windows Event Log (T1685.001)](https://attack.mitre.org/techniques/T1685/001/)

<!--- Results --->
%TestResult%
