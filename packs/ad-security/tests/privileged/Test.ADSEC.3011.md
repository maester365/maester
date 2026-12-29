Every privileged account is a way to take over the domain: its password can be phished, guessed or stolen from any machine it signs in to. The more there are, the harder they are to protect and review. Most organisations need only a handful of domain administrators; everyday tasks should use delegated, lower-privileged accounts.

This check counts enabled Tier 0 user accounts and fails when there are more than the `ADSEC.MaxPrivilegedAccounts` setting (50 by default). Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

The limit is a ceiling for spotting sprawl, not a target. Microsoft recommends that Enterprise Admins, Domain Admins and Administrators have no permanent members day to day apart from the built-in Administrator account, with membership granted only when needed. Lower the setting as you get closer to that.

#### Remediation action

1. Review the membership of each group in the table, and remove accounts that do not need full control of the domain.
2. Delegate specific tasks (password resets, joining computers, managing groups) on the OUs concerned, instead of giving group membership.
3. Consider just-in-time access, such as time-limited group membership, for occasional administrative work.

#### Related links

- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [Microsoft Learn: Best practices for securing Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/best-practices-for-securing-active-directory)

<!--- Results --->
%TestResult%
