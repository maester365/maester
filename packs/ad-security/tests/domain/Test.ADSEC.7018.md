A zone transfer copies a whole DNS zone: every host name and address in it. Allowing transfers to any server lets anyone who can reach the DNS server list every computer, server and service in the domain in one request, without having to sign in. Active Directory-integrated zones replicate through Active Directory and do not need zone transfers at all, unless secondary servers outside the domain are used.

This check lists primary and secondary zones whose transfer setting is **To any server**. It reads the zones of each domain controller that runs the DNS Server service through CIM (WinRM, then DCOM; class `MicrosoftDNS_Zone`), as the account the pack connected with, which needs administrator or DnsAdmins rights. Zones Windows creates itself are left out. Domain controllers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. In the DNS Manager, each zone listed, **Properties > Zone Transfers**: turn off **Allow zone transfers**, or allow them only to the servers listed on the Name Servers tab or to named servers:
   ```powershell
   Set-DnsServerPrimaryZone -ComputerName <dc> -Name <zone> -SecureSecondaries NoTransfer
   ```

#### Related links

- [Microsoft Learn: Set-DnsServerPrimaryZone](https://learn.microsoft.com/powershell/module/dnsserver/set-dnsserverprimaryzone)
- [ANSSI Active Directory checklist: misconfigured DNS zones (vuln_dnszone_bad_prop)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dnszone_bad_prop)
- [MITRE ATT&CK: Gather Victim Network Information: DNS (T1590.002)](https://attack.mitre.org/techniques/T1590/002/)

<!--- Results --->
%TestResult%
