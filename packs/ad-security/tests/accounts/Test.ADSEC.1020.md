Accounts that nobody uses still work for anyone who learns their password, and their misuse is unlikely to be noticed because no one is watching them. They are typically left behind by people who left, test and temporary accounts, and accounts created for tools that are gone.

This check lists enabled user accounts that have not signed in (`lastLogonTimestamp`, which can lag by up to 14 days) and have not changed their password (`pwdLastSet`) for longer than `ADSEC.InactiveDays` (45 days by default), including accounts that have never signed in. Accounts created in the last 14 days are left out, and so are Tier 0 accounts, which `ADSEC.3003` reports. The ASD ISM (ISM-1404) asks for unused access to be disabled after 45 days. ANSSI flags more than 5% of accounts dormant, and rates more than 25% as its most serious level (grade 1); the result gives the share, so a domain over 25% can be treated as High.

Service accounts that only authenticate in ways that do not update `lastLogonTimestamp` may appear here: confirm with their owners before disabling them.

#### Remediation action

1. Confirm with each account's owner or manager whether it is still needed.
2. Disable unneeded accounts, and delete them after a waiting period:
   ```powershell
   Disable-ADAccount -Identity <sAMAccountName>
   ```
3. Automate it: disable accounts after 45 days without use as part of your leaver process.
4. Exclude accounts that must stay enabled with `ADSEC.Exclusions` for `ADSEC.1020`, recording why.

#### Related links

- [ASD Information Security Manual (ISM-1404)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: dormant accounts (vuln_user_accounts_dormant)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_user_accounts_dormant)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)

<!--- Results --->
%TestResult%
