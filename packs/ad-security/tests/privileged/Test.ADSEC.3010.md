Foreign security principals stand for accounts and groups of trusted external domains or forests, and for some well-known identities. One in a privileged group gives administrators of the other domain, or anyone who compromises it, control of this domain. The security of this domain then depends on the other one, which defeats the purpose of a separate forest.

This check lists foreign security principals that are direct or nested members of Tier 0 groups. The name is shown when it can be resolved; a bare SID may belong to a domain that no longer exists.

#### Remediation action

1. Remove the foreign principals from the privileged groups, and grant cross-forest administrators only what they need, through accounts in this forest.
2. Remove foreign principals whose SID cannot be resolved: their domain may be gone.

#### Related links

- [Microsoft Learn: Foreign-Security-Principal class](https://learn.microsoft.com/windows/win32/adschema/c-foreignsecurityprincipal)
- [MITRE ATT&CK: Trusted Relationship (T1199)](https://attack.mitre.org/techniques/T1199/)

<!--- Results --->
%TestResult%
