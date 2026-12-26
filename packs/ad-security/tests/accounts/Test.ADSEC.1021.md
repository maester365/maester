`sIDHistory` keeps the SIDs an account had in a domain it was migrated from, so it keeps access to resources there during a migration. Every SID in it is added to the account's access token. Once a migration is over, the history only widens access in ways that are hard to see in reviews, and an attacker who can write it can use it to grant hidden rights. ASD, CISA and NSA, and the ASD ISM (ISM-1936, ISM-1937), say the attribute should not be used and should be checked for weekly; ANSSI flags any SID history.

This check lists every SID history value that `ADSEC.9006` does not already report (it covers privileged SIDs, built-in groups and SIDs of this domain). Values from domains this domain no longer trusts are marked: they no longer grant access to anything and can be removed straight away.

#### Remediation action

1. Confirm that resources in the source domains have been re-permissioned to the accounts' current SIDs (for example with the Active Directory Migration Tool's security translation).
2. Remove the SID history:
   ```powershell
   Set-ADUser <account> -Remove @{ sIDHistory = '<SID>' }
   ```
3. Turn on SID filtering on the remaining trusts (`ADSEC.8003`).

#### Related links

- [Microsoft Learn: SID-History attribute](https://learn.microsoft.com/windows/win32/adschema/a-sidhistory)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1936, ISM-1937)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: accounts with SID history (vuln_sidhistory_present)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_sidhistory_present)
- [MITRE ATT&CK: Access Token Manipulation: SID-History Injection (T1134.005)](https://attack.mitre.org/techniques/T1134/005/)

<!--- Results --->
%TestResult%
