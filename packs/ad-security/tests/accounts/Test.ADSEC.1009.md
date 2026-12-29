An account's primary group (`primaryGroupID`) gives it membership of that group without appearing in the group's `member` attribute. Many tools and reviews read only `member`, so a user whose primary group is, say, Domain Admins is a hidden administrator. Changing the primary group is a known way to keep access quietly.

This check lists accounts whose primary group is not the default: Domain Users for users, Domain Computers for computers and managed service accounts, Domain Controllers or Read-only Domain Controllers for domain controllers, and Domain Guests for Guest. Trust accounts (the `<domain>$` accounts of incoming trusts) are given their primary group by Windows (Domain Users, or from Windows Server 2025 the External Trust Accounts or Forest Trust Accounts group), so they are listed only when their primary group is a Tier 0 group. It marks accounts whose primary group is a built-in group (relative ID below 1000), such as Domain Admins: ANSSI rates that case among its most severe findings (grade 1), and any other changed primary group as grade 3.

#### Remediation action

1. Deal with the accounts marked "Built-in group" first. For each account, confirm why the primary group was changed. Some old applications (for example on macOS or UNIX integration) needed it; most do not.
2. Set the primary group back to the default, after adding the account to that group if needed:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -Replace @{ primaryGroupID = 513 }
   ```
3. Review the membership of any privileged group that was used as a primary group.

#### Related links

- [ANSSI Active Directory checklist: accounts with a primary group ID below 1000 (vuln_primary_group_id_1000)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_primary_group_id_1000)
- [ANSSI Active Directory checklist: accounts with a modified primary group ID (vuln_primary_group_id_nochange)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_primary_group_id_nochange)
- [Microsoft Learn: Primary-Group-ID attribute](https://learn.microsoft.com/windows/win32/adschema/a-primarygroupid)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
