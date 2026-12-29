The schema defines every class and attribute in the forest, including the default permissions each new object gets (`defaultSecurityDescriptor`) and which attributes are confidential. A principal that can change it can, for example, give itself rights over every new user or make protected attributes readable, across the whole forest; schema changes cannot be undone. By default only Schema Admins can change the schema.

This check lists principals outside Tier 0 with full control, permission, owner, all-property or create rights on the schema partition's root (`CN=Schema,CN=Configuration`), including a non-Tier 0 owner. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove the unexpected entries from the schema partition's permissions (with the Active Directory Schema snap-in, Permissions, or with `dsacls`).
2. Find out who added them; application installers sometimes need schema rights temporarily and should not keep them.

#### Related links

- [Microsoft Learn: Active Directory schema](https://learn.microsoft.com/windows/win32/ad/active-directory-schema)
- [ANSSI Active Directory checklist: dangerous permissions on schema objects (vuln_permissions_schema)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_schema)

<!--- Results --->
%TestResult%
