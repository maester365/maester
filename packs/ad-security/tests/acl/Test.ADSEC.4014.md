An account's primary group (`primaryGroupID`) makes it a member of that group without the account appearing in the group's `member` attribute (see `ADSEC.1009`). An attacker who sets an account's primary group to a privileged group, and then denies everyone permission to read `primaryGroupID`, hides that membership from most tools and reviews, including those run by administrators.

Every user, computer and managed service account has a primary group, so the attribute is missing only when the account running the check may not read it. This check lists those accounts. Run it as a Domain Admin: for an ordinary account, unusual but legitimate permissions can also hide the attribute.

#### Remediation action

1. Look at the permissions of each account listed for entries that deny reading `primaryGroupID` (or all properties), and remove them:
   ```powershell
   dsacls "<distinguished name>"
   ```
2. Check the primary group once it can be read, and set it back to the default if needed (`ADSEC.1009`).
3. Treat a hidden privileged primary group as a sign of compromise.

#### Related links

- [Microsoft Learn: Primary-Group-ID attribute](https://learn.microsoft.com/windows/win32/adschema/a-primarygroupid)
- [ANSSI Active Directory checklist: security descriptor preventing all account attributes from being read (vuln_rp)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rp)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
