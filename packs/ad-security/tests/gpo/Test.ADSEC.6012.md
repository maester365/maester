Signing in to a domain controller, at its console or through Remote Desktop, puts the account in a session on the most sensitive computer in the domain. From there a local privilege escalation flaw, a credential left in memory by an administrator, or a misconfigured service gives control of the whole domain, and the account's own credentials are exposed to whatever runs there. The Default Domain Controllers Policy lets only administrators and the built-in operator groups sign in; a GPO that adds others widens that.

This check reads the security template (`GptTmpl.inf`) of the GPOs linked to the Domain Controllers OU or to the domain, and lists principals outside Tier 0 granted **Allow log on locally** or **Allow log on through Remote Desktop Services**. A GPO linked to the Domain Controllers OU takes precedence over one linked to the domain, so a right set by a domain-linked GPO is listed only when no GPO linked to the Domain Controllers OU sets the same right (an enforced domain link, which would win, is not considered). Enterprise Domain Controllers may sign in locally, as the CIS benchmark allows. A grant written as a name instead of a SID is listed as it is written. GPOs linked to sites are not read. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed.

#### Remediation action

1. Open each GPO listed in the Group Policy Management Console and go to **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > User Rights Assignment**.
2. Set **Allow log on locally** to Administrators and Enterprise Domain Controllers, and **Allow log on through Remote Desktop Services** to Administrators, in the GPO that applies to domain controllers.
3. Give staff who need to manage domain controllers a separate Tier 0 account rather than adding their everyday accounts or groups to these rights.

#### Related links

- [Microsoft Learn: Allow log on locally](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/allow-log-on-locally)
- [Microsoft Learn: Securing domain controllers against attack](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/securing-domain-controllers-against-attack)
- [CIS Microsoft Windows Server 2025 Benchmark (2.2.7)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (2.2.9)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [ASD Information Security Manual (ISM-1927)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ASD Information Security Manual (ISM-1688)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Remote Services: Remote Desktop Protocol (T1021.001)](https://attack.mitre.org/techniques/T1021/001/)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)

<!--- Results --->
%TestResult%
