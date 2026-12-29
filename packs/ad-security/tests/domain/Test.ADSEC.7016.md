LDAP signing does not apply to LDAP over TLS (LDAPS, port 636): the TLS channel already protects the traffic, but not who set it up. An attacker can open their own TLS channel to the domain controller and relay a victim's NTLM authentication inside it. *Channel binding* ties the authentication to the TLS channel it was made for, so relayed authentication fails. Domain controllers check it only when `LdapEnforceChannelBinding` is 2 (always); with 1 they check it only for clients that send binding information, which a relaying attacker does not.

This check reads `LdapEnforceChannelBinding` under `HKLM\SYSTEM\CurrentControlSet\Services\NTDS\Parameters` on each domain controller and lists those where it is not 2. A value that is not set means the operating system's default applies; set it explicitly. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Find clients that do not support channel binding: with LDAP interface event logging on, look for events 3039 on the domain controllers, and update them.
2. Set **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options > Domain controller: LDAP server channel binding token requirements** to **Always** in a GPO linked to the Domain Controllers OU.

#### Related links

- [Microsoft Security Response Center: ADV190023 LDAP channel binding and LDAP signing](https://msrc.microsoft.com/update-guide/vulnerability/ADV190023)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.5.3)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
