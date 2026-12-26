Windows' security options decide how computers authenticate to each other and what anonymous users can see. Their defaults are mostly safe, and a GPO is the usual way they get weakened: often to keep an old application or device working, and then left in place. Each of the settings this check looks for opens a known path: blank local passwords usable over the network; LDAP requests that can be tampered with or read in transit; computer passwords that never change, so a stolen one keeps working; LM and NTLMv1 responses, which can be cracked or relayed easily; anonymous enumeration of accounts and shares; and SYSVOL and NETLOGON read without mutual authentication, so a spoofed server can hand computers its own Group Policy.

This check reads the security template (`GptTmpl.inf`) and the Administrative Templates settings (`Registry.pol`) on the computer side of every GPO in SYSVOL, and lists these settings where a GPO sets them weaker than the CIS benchmark recommends:

- **Accounts: Limit local account use of blank passwords to console logon only** = Disabled
- **Domain controller: Allow server operators to schedule tasks** = Enabled, and **Domain controller: Refuse machine account password changes** = Enabled, in GPOs linked to the domain or the Domain Controllers OU
- **Domain member: Disable machine account password changes** = Enabled, or **Maximum machine account password age** of 0 or more than 30 days
- **Network security: LAN Manager authentication level** below 3 (computers send LM or NTLMv1), or below 5 in GPOs linked to the domain or the Domain Controllers OU (domain controllers still accept them)
- **Network security: LDAP client signing requirements** = None, and **LDAP client encryption requirements** = None
- **Network access: Do not allow anonymous enumeration of SAM accounts** = Disabled, **Let Everyone permissions apply to anonymous users** = Enabled, **Restrict anonymous access to Named Pipes and Shares** = Disabled, **Shares that can be accessed anonymously** not empty, **Allow anonymous SID/Name translation** = Enabled
- **Network security: Allow LocalSystem NULL session fallback** = Enabled
- **Recovery console: Allow automatic administrative logon** = Enabled
- **Hardened UNC Paths** rules for NETLOGON or SYSVOL with `RequireMutualAuthentication=0` or `RequireIntegrity=0`

Settings a GPO leaves undefined are not listed; storing LAN Manager hashes is checked by `ADSEC.6001`, and what domain controllers actually enforce for LDAP signing by `ADSEC.7015`. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. Open each GPO listed and go to **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options** (or **Administrative Templates > Network > Network Provider** for hardened UNC paths).
2. Set each setting to the CIS recommendation shown, or to **Not Defined** to return to Windows' default, after finding out what needed the weaker value and fixing or isolating it.
3. For the LAN Manager authentication level, audit NTLM use first (**Network security: Restrict NTLM: Audit NTLM authentication in this domain**) so that remaining NTLMv1 clients can be found before domain controllers refuse them.

#### Related links

- [Microsoft Learn: Security Options](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/security-options)
- [Microsoft Learn: Network security: LAN Manager authentication level](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-lan-manager-authentication-level)
- [Microsoft Learn: MS15-011: Hardened UNC paths](https://learn.microsoft.com/troubleshoot/windows-server/networking/hardened-unc-paths-unc-paths-hardened)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (18.6.14.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [ASD Information Security Manual (ISM-1055)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)
- [MITRE ATT&CK: Valid Accounts: Local Accounts (T1078.003)](https://attack.mitre.org/techniques/T1078/003/)

<!--- Results --->
%TestResult%
