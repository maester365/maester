A principal that can change a privileged object can usually become privileged itself. The rights that matter include full control, changing permissions or owner, writing all properties, resetting the password, adding members to a group, and writing sensitive attributes: `msDS-KeyCredentialLink` (shadow credentials), `msDS-AllowedToActOnBehalfOfOtherIdentity` (resource-based delegation, for example on a domain controller or krbtgt), `servicePrincipalName` (targeted Kerberoasting), `userPrincipalName`, `scriptPath`, `userAccountControl`, `altSecurityIdentities` and delegation targets.

This check reads the permissions of every Tier 0 object (privileged groups and their members, domain controllers, the built-in Administrator and krbtgt) and lists principals outside Tier 0 that hold any of these rights, directly or through a property set. Owners are reported separately by `ADSEC.4006`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected permission. For members of protected groups, also check AdminSDHolder (`ADSEC.4002`): SDProp restores its permissions every hour.
2. For domain controllers and other objects outside AdminSDHolder protection, look at the permissions on their OU too, since they may be inherited.
3. Investigate permissions nobody can explain.

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)
- [ANSSI Active Directory checklist: dangerous permissions on privileged group members (vuln_privileged_members_perm)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_privileged_members_perm)
- [ANSSI Active Directory checklist: dangerous permissions on domain controller objects (vuln_permissions_dc)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_dc)

<!--- Results --->
%TestResult%
