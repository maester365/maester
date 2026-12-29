The Reanimate-Tombstones extended right on the domain object allows restoring deleted objects. Restoring a deleted privileged account or group can bring back its group memberships and other rights, and a restored object can be placed where the restorer has control over it. The right is held by Tier 0 groups by default.

This check lists principals outside Tier 0 that hold Reanimate-Tombstones on the domain object, directly or through all extended rights or full control. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

Remove the right from principals that do not need it. Object restores should be done by Tier 0 administrators, for example with the Active Directory Recycle Bin.

#### Related links

- [Microsoft Learn: Reanimate-Tombstones extended right](https://learn.microsoft.com/windows/win32/adschema/r-reanimate-tombstones)
- [ANSSI Active Directory checklist: dangerous permissions on naming context roots (vuln_permissions_naming_context)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_naming_context)

<!--- Results --->
%TestResult%
