A privileged account that nobody uses still works for an attacker who obtains its password, and its misuse is less likely to be noticed. Unused privileged accounts are often left behind by people who changed roles, projects, vendors and old tools.

This check lists enabled Tier 0 user accounts whose `lastLogonTimestamp` is older than the `ADSEC.InactiveDays` setting (45 days by default) or never set. The ASD ISM (ISM-1648) asks for privileged access to be disabled after 45 days of inactivity. Accounts created in the last 14 days are left out. `lastLogonTimestamp` can lag by up to 14 days. Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

#### Remediation action

1. Confirm with each account's owner whether it is still needed.
2. Remove unneeded accounts from privileged groups, and disable them:
   ```powershell
   Disable-ADAccount -Identity <sAMAccountName>
   ```
3. Keep break-glass accounts, but exclude them by name in `ADSEC.Exclusions` for `ADSEC.3003`, and monitor their use.

#### Related links

- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [ASD Information Security Manual (ISM-1648)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
