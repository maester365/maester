NTLM cannot use multi-factor authentication, and its responses can be relayed to other servers or, with a stolen password hash, replayed without the password (pass-the-hash). ASD, CISA and NSA ask for NTLM to be disabled wherever possible. Few domains can turn it off at once: some applications, devices and scripts still use it, and denying NTLM before they are found breaks them. Domain controllers can record every NTLM authentication they handle, which is how those dependencies are found, and Microsoft Defender for Identity (MDI) needs the same events for its NTLM-based detections.

#### How the check decides

The check reads each value below from each domain controller's registry, which is what the domain controller actually uses, however it was set (Group Policy, by hand, or not at all). A value that is not set counts as 0, the Windows default, which is off. Each value must meet the stricter of the CIS Microsoft Windows Server 2025 Benchmark and MDI's required NTLM auditing; one row is listed per value that does not, per domain controller.

| Registry value | Policy | Required | CIS | MDI |
| --- | --- | --- | --- | --- |
| `Netlogon\Parameters\AuditNTLMInDomain` | **Network security: Restrict NTLM: Audit NTLM authentication in this domain** | 7 (Enable all) | 2.3.11.12: Enable all | Enable all |
| `Lsa\MSV1_0\AuditReceivingNTLMTraffic` | **Network security: Restrict NTLM: Audit Incoming NTLM Traffic** | 2 (Enable auditing for all accounts) | 2.3.11.11: Enable auditing for all accounts | Enable auditing for all accounts |
| `Lsa\MSV1_0\RestrictSendingNTLMTraffic` | **Network security: Restrict NTLM: Outgoing NTLM traffic to remote servers** | 1 (Audit all) or 2 (Deny all) | 2.3.11.13: Audit all or higher | Audit all |

Each row also shows **Network security: Restrict NTLM: NTLM authentication in this domain** (`RestrictNTLMInDomain`), for information only: whether NTLM is still allowed is a decision each organisation reaches once the audit shows what depends on it, so it never fails the check. The events are written to **Applications and Services Logs > Microsoft > Windows > NTLM > Operational**. Whether domain controllers accept NTLMv1 is checked by `ADSEC.7036` (`LmCompatibilityLevel`). Each row names the setting, so one that cannot be changed yet can be excluded on its own with `ADSEC.Exclusions` for `ADSEC.7037`. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. In a GPO linked to the Domain Controllers OU, under **Security Settings > Local Policies > Security Options**, set **Network security: Restrict NTLM: Audit NTLM authentication in this domain** to **Enable all**, **Network security: Restrict NTLM: Audit Incoming NTLM Traffic** to **Enable auditing for all accounts**, and **Network security: Restrict NTLM: Outgoing NTLM traffic to remote servers** to **Audit all**.
2. Collect the NTLM Operational logs centrally, and work through the accounts, servers and applications that still use NTLM: move them to Kerberos, or list the servers that must keep it in **Add server exceptions in this domain**.
3. Then restrict NTLM with **Network security: Restrict NTLM: NTLM authentication in this domain**, starting with the narrowest setting, and keep auditing.

#### Related links

- [Microsoft Learn: Configure Windows event auditing for Microsoft Defender for Identity (NTLM auditing)](https://learn.microsoft.com/defender-for-identity/deploy/configure-windows-event-collection)
- [Microsoft Learn: Network security: Restrict NTLM: Audit NTLM authentication in this domain](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-restrict-ntlm-audit-ntlm-authentication-in-this-domain)
- [Microsoft Learn: Network security: Restrict NTLM: NTLM authentication in this domain](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-restrict-ntlm-ntlm-authentication-in-this-domain)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.11)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.12)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.13)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Use Alternate Authentication Material: Pass the Hash (T1550.002)](https://attack.mitre.org/techniques/T1550/002/)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)

<!--- Results --->
%TestResult%
