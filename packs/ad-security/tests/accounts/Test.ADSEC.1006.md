A password that has not changed for a long time has had more time to leak, be reused elsewhere or be cracked from an old capture. Very old passwords also predate today's password policy, so they may be short or simple. Accounts like this are often forgotten: service accounts, test accounts and leavers' accounts that were never disabled.

This check lists enabled user accounts whose password is older than the `ADSEC.StalePasswordDays` setting (1095 days, 3 years, by default). Accounts that must change their password at next sign-in are not included.

The default follows ANSSI, which counts an account as dormant when its password is more than 3 years old. It is deliberately not a forced-expiry interval: NIST SP 800-63B-4 and Microsoft's security baseline advise against periodic password changes, and ask for a change only when a password may be compromised.

#### Remediation action

1. Disable accounts that are no longer used (the "Last sign-in" column helps; it can lag by up to 14 days).
2. For accounts in use, have the owner set a new password, or reset it for service accounts and update the services that use it.
3. Move service accounts to group Managed Service Accounts (gMSA), which rotate their passwords automatically (ASD, CISA and NSA guidance).

#### Related links

- [ANSSI Active Directory checklist: dormant accounts (vuln_user_accounts_dormant)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_user_accounts_dormant)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [Microsoft Learn: Maximum password age](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-password-age)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)

<!--- Results --->
%TestResult%
