A zone that accepts **nonsecure and secure** dynamic updates lets any host on the network add or change records in it without signing in. An attacker can then overwrite the address of a server (a file server, a proxy name such as `wpad`, or a host name in a script) and receive the connections and credentials meant for it. Active Directory-integrated zones support **secure only** updates, where each record is owned by the computer that registered it.

This check lists zones whose dynamic update setting is **Nonsecure and secure**. Which authenticated users can create records in secure zones is a separate question, checked by Maester's built-in `AD-DNS-20`. It reads the zones of each domain controller that runs the DNS Server service through CIM (WinRM, then DCOM; class `MicrosoftDNS_Zone`), as the account the pack connected with, which needs administrator or DnsAdmins rights. Zones Windows creates itself are left out. Domain controllers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. For each zone listed, set dynamic updates to **Secure only** (Active Directory-integrated zones) or **None**:
   ```powershell
   Set-DnsServerPrimaryZone -ComputerName <dc> -Name <zone> -DynamicUpdate Secure
   ```
2. Check the zone for records registered while it accepted nonsecure updates that point to unexpected addresses.

#### Related links

- [Microsoft Learn: Set-DnsServerPrimaryZone](https://learn.microsoft.com/powershell/module/dnsserver/set-dnsserverprimaryzone)
- [ANSSI Active Directory checklist: misconfigured DNS zones (vuln_dnszone_bad_prop)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dnszone_bad_prop)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)

<!--- Results --->
%TestResult%
