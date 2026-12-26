Members of DnsAdmins can make the DNS Server service load a DLL of their choice, and the service usually runs as SYSTEM on domain controllers: membership is equivalent to Domain Admin (`ADSEC.3012`). DnsAdmins is not one of the groups Active Directory protects with AdminSDHolder, so its permissions are whatever was set on it or inherited from its container, and delegations made for DNS or help desk teams often reach it. Whoever can add members to it, change its permissions or owns it can make themselves a member.

This check reads the permissions of the DnsAdmins group and lists principals outside Tier 0 with full control, changing its permissions or owner, writing its members or all properties, adding themselves, or owning it. ANSSI rates dangerous permissions on DnsAdmins at its highest level. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected permission (Active Directory Users and Computers with Advanced Features, DnsAdmins, Security tab), and make a Tier 0 group its owner.
2. If permissions are inherited from the container DnsAdmins sits in, fix them there, or turn off inheritance on DnsAdmins and keep only the default entries.
3. Check DnsAdmins' members (`ADSEC.3012`): a principal that could change the group may already have added someone.

#### Related links

- [ANSSI Active Directory checklist: dangerous permissions on the DnsAdmins group (vuln_dnsadmins)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dnsadmins)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)
- [MITRE ATT&CK: Hijack Execution Flow (T1574)](https://attack.mitre.org/techniques/T1574/)

<!--- Results --->
%TestResult%
