The domain object (the root of the domain partition) holds the domain-wide settings and the permissions that every other object inherits. Full control, the right to change its permissions or owner, write access to all its properties or all its extended rights each lets a principal take over the domain: for example by granting itself the replication rights used for DCSync, or permissions that all objects inherit.

This check lists principals outside Tier 0 with those rights on the domain object itself, including a non-Tier 0 owner. Permissions that only pass down to child objects are reported by `ADSEC.4009`; replication rights by `ADSEC.4001`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected entry from the domain object's permissions (Active Directory Users and Computers, domain properties, Security tab, Advanced).
2. Applications that installed broad rights (older Exchange versions, for example) have documented steps to reduce them; follow those rather than removing entries blindly.
3. Investigate entries nobody can explain.

#### Related links

- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)
- [ANSSI Active Directory checklist: dangerous permissions on naming context roots (vuln_permissions_naming_context)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_naming_context)

<!--- Results --->
%TestResult%
