The longer a privileged account keeps the same password, the longer a leaked, reused or cracked copy of it gives control of the domain. Old passwords may also predate the current password policy.

This check lists enabled Tier 0 user accounts whose password is older than the `ADSEC.AdminPasswordDays` setting (1095 days, 3 years, by default), including accounts that have never set one. Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

The default follows ANSSI, which expects privileged account passwords to be renewed at least every 3 years and rates older ones as grade 1, but warns that renewing them too often leads to weaker passwords. NIST SP 800-63B-4 likewise advises against periodic changes, and asks for a change whenever a password may be compromised.

#### Remediation action

1. Have each administrator set a new, long password; reset service account passwords and update the services that use them.
2. Remove accounts from privileged groups if they no longer need to be there.
3. Consider a privileged access management tool that rotates privileged passwords automatically.

#### Related links

- [ANSSI Active Directory checklist: privileged accounts with a password unchanged for more than 3 years (vuln_password_change_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_priv)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)

<!--- Results --->
%TestResult%
