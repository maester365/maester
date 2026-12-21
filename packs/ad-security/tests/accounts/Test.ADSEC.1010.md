Domain members change their computer account password every 30 days by default. An enabled computer account whose password is much older is usually a machine that no longer exists, or one where password changes were turned off. A stale account still works: anyone who has its old password or hash, for example from a discarded disk or backup, can use it to authenticate to the domain.

This check lists enabled computer accounts whose password is older than the `ADSEC.ComputerPasswordDays` setting (45 days by default). The default follows ANSSI, which flags servers whose password is more than 45 days old, and gives one missed 30-day rotation (the Windows default, which ASD, CISA and NSA also recommend) plus a margin. The seamless single sign-on account `AZUREADSSOACC` is checked separately by `ADSEC.9501`.

#### Remediation action

1. Disable computer accounts that are no longer in use, and delete them after a waiting period.
2. For machines still in use, find out why the password is not changing. Check the "Domain member: Disable machine account password changes" and "Maximum machine account password age" policies.
3. Exclude appliances that cannot change their password (for example some NAS devices) with `ADSEC.Exclusions` for `ADSEC.1010`, and record why.

#### Related links

- [Microsoft Learn: Domain member: Disable machine account password changes](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/domain-member-disable-machine-account-password-changes)
- [Microsoft Learn: Domain member: Maximum machine account password age](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/domain-member-maximum-machine-account-password-age)
- [ANSSI Active Directory checklist: servers whose computer account password is unchanged for more than 45 days (vuln_password_change_server_no_change_45)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_server_no_change_45)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)

<!--- Results --->
%TestResult%
