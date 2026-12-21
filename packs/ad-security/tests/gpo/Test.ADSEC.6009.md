Link-Local Multicast Name Resolution (LLMNR) is a fallback Windows uses when DNS cannot resolve a name: the computer asks the whole local network. Anyone on the same network can answer, claim to be the server that was asked for, and receive the user's NTLM authentication, which can be cracked offline or relayed to other servers. Mistyped share names and stale drive mappings make such lookups common. Turning LLMNR off is standard hardening, and a GPO that turns it back on undoes that for every computer it applies to.

This check reads the Administrative Templates settings (`Registry.pol`) and Group Policy Preferences registry items (`Registry.xml`) on the computer side of every GPO in SYSVOL, and lists GPOs that set **Turn off multicast name resolution** to **Disabled** (`EnableMulticast` = 1 under `HKLM\Software\Policies\Microsoft\Windows NT\DNSClient`). The result also says when no GPO turns LLMNR off. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. In each GPO listed, go to **Computer Configuration > Policies > Administrative Templates > Network > DNS Client** and set **Turn off multicast name resolution** to **Enabled** (or **Not Configured**, if another GPO turns it off).
2. Link a GPO that sets it to **Enabled** to the domain, so every computer has LLMNR off.
3. Turn off NetBIOS over TCP/IP as well where the estate allows it: it has the same weakness.

#### Related links

- [Microsoft Learn: Turn off multicast name resolution (Policy CSP ADMX_DnsClient)](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-admx-dnsclient#turn_off_multicast)
- [MITRE ATT&CK: Adversary-in-the-Middle: Name Resolution Poisoning and SMB Relay (T1557.001)](https://attack.mitre.org/techniques/T1557/001/)
- [CIS Microsoft Windows Server 2025 Benchmark (18.6.4.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
