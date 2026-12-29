A privileged account whose password never expires (`DONT_EXPIRE_PASSWORD`) usually keeps one password for years. If that password leaks, is reused elsewhere or is cracked from an old capture, it gives control of the domain for as long as it stays the same. Service accounts in privileged groups are the most common case.

Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

#### Remediation action

1. For people's admin accounts, clear the flag so the password policy applies, or better, use a fine-grained password policy with a long minimum length for administrators:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -PasswordNeverExpires $false
   ```
2. Take service accounts out of privileged groups and give them only the rights they need. Where that is not possible, use a gMSA or a managed random password of at least 30 characters that is changed on a schedule (ASD, CISA and NSA guidance).

ANSSI rates a privileged account with a never-expiring password among its most severe findings (grade 1).

#### Related links

- [ANSSI Active Directory checklist: privileged accounts with never-expiring passwords (vuln_dont_expire_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dont_expire_priv)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)

<!--- Results --->
%TestResult%
