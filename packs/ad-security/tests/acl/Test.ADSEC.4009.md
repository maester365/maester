Delegating administration on OUs is good practice, but some delegated rights are far stronger than they look. Resetting passwords, writing all properties, full control, or writing `msDS-KeyCredentialLink`, `msDS-AllowedToActOnBehalfOfOtherIdentity`, `servicePrincipalName`, `userPrincipalName`, `scriptPath` or `userAccountControl` each lets the delegate take over every account the permission applies to: by setting shadow credentials, configuring resource-based delegation on computers, Kerberoasting users or changing their sign-in name. Delegations made years ago for one task are often broader than needed, or granted to groups that are too large.

This check lists permissions set directly (not inherited) on the domain root, each OU and the default Users, Computers and Managed Service Accounts containers, which grant those rights to principals outside Tier 0. "Applies to" shows the object classes they reach. Many results are intended (a help desk resetting passwords, for example): review them, narrow them where possible, and exclude reviewed principals with `ADSEC.Exclusions` for `ADSEC.4009`. Privileged accounts are protected from these delegations by AdminSDHolder unless `ADSEC.3006` reports otherwise. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. For each entry, confirm who needs it and for which objects.
2. Narrow broad rights: for example, reset password and `pwdLastSet` only on user objects, instead of full control or all properties on all objects.
3. Remove delegations to large groups such as Domain Users, Authenticated Users or Everyone.

#### Related links

- [Microsoft Learn: Delegating administration by using OU objects](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/delegating-administration-by-using-ou-objects)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
