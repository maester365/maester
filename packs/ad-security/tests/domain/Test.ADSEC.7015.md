Without LDAP signing, a client can bind to a domain controller over plain LDAP (port 389) and send requests that nobody has signed. An attacker who relays another computer's or user's NTLM authentication to LDAP can then act as that account in the directory: grant itself rights, add a computer, or set resource-based delegation or shadow credentials on the account it relayed. Requiring signing on the domain controller (setting **Domain controller: LDAP server signing requirements** to **Require signing**) stops relays to plain LDAP.

This check reads `LDAPServerIntegrity` under `HKLM\SYSTEM\CurrentControlSet\Services\NTDS\Parameters` on each domain controller; 2 means signing is required. Windows Server 2025 and later also require signing through a separate policy, **Domain controller: LDAP server signing requirements Enforcement**, which wins over `LDAPServerIntegrity` and is on unless set to Disabled. Its state cannot be read remotely, so a domain controller on Windows Server 2025 or later (build 26100 or higher, read from its registry) counts as requiring signing, and the result names those that rely on this default. Any other domain controller without `LDAPServerIntegrity` = 2 is listed. (Asking the domain controller directly would mean sending a real password in clear text, which the check does not do.) It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Find the clients that still bind without signing: turn on LDAP interface event logging (16 LDAP Interface Events = 2) and look for events 2889 on the domain controllers.
2. Set **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options > Domain controller: LDAP server signing requirements** to **Require signing** in a GPO linked to the Domain Controllers OU.
3. Require LDAP channel binding as well (`ADSEC.7016`), which protects LDAPS the same way.

#### Related links

- [Microsoft Learn: How to enable LDAP signing in Windows Server](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/enable-ldap-signing-in-windows-server)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)
- [ASD Information Security Manual (ISM-1929)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.5.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
