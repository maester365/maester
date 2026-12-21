Members of DnsAdmins manage the DNS Server service, which usually runs on domain controllers as SYSTEM. A DnsAdmins member can configure the service to load a DLL of their choice (`ServerLevelPluginDll`) and restart it, which runs their code on a domain controller. Membership is therefore equivalent to Domain Admin, though it is often given to network or DNS teams.

This check lists direct and nested members of DnsAdmins that are not already Tier 0.

#### Remediation action

1. Remove members who do not need to manage DNS servers:
   ```powershell
   Remove-ADGroupMember -Identity 'DnsAdmins' -Members <sAMAccountName>
   ```
2. Give DNS teams the rights to manage zones and records only (on the zones in the directory), which does not need DnsAdmins.
3. Treat any remaining members as Tier 0, and add them to `ADSEC.ExtraTier0Sids`.

#### Related links

- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)
- [MITRE ATT&CK: Hijack Execution Flow (T1574)](https://attack.mitre.org/techniques/T1574/)

<!--- Results --->
%TestResult%
