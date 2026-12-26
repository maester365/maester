The `MicrosoftDNS` containers hold the Active Directory-integrated DNS zones and the DNS server settings: one under `CN=System` of the domain, and one in each DNS application partition (`DomainDnsZones`, `ForestDnsZones`). The DNS Server service, which usually runs on domain controllers as SYSTEM, acts on what these containers hold. ANSSI rates write access to them at its most serious level, because it can lead to running code on the DNS servers, and recommends delegating DNS management on individual zones instead.

This check lists permissions set directly on these containers (not inherited) that give principals outside Tier 0 control: full control, changing permissions or owner, writing properties, extended rights, or ownership. DnsAdmins holds such rights by default and is not listed; its members are checked by `ADSEC.3012`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove explicit entries for principals that are not Tier 0 from the container's Security tab (ADSI Edit, the domain partition or the application partition), or with `dsacls <container DN> /R <principal>`.
2. Delegate day-to-day DNS work on the zones that need it, as ANSSI describes, rather than on the containers.

#### Related links

- [Microsoft Learn: Active Directory security groups (DnsAdmins)](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups#dnsadmins)
- [ANSSI Active Directory checklist: dangerous permissions on MicrosoftDNS server objects (vuln_permissions_msdns)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_msdns)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
