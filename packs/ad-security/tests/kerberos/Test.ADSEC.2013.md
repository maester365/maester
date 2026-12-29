A service principal name (SPN) on an account lets clients ask for Kerberos service tickets to it. Any authenticated user can request such a ticket, and part of it is encrypted with a key derived from the account's password, so it can be cracked offline ("Kerberoasting"). For computer accounts and managed service accounts the password is long and random, so this does not matter. For a user account running a service, the password was chosen by a person, often long ago, and the account is often privileged.

This check lists enabled user accounts with at least one SPN, with when their password was last set and the encryption types they allow, and marks Tier 0 accounts. It is a review list: each account should have a managed random password of at least 30 characters, allow AES only, and ideally be replaced by a group managed service account (ASD, CISA and NSA; ISM-1795, ISM-1619). `ADSEC.2009` reports SPN accounts without AES; Maester's built-in `AD-SPN-12` reports Domain Admins with SPNs.

#### Remediation action

1. Replace user accounts that run services with group managed service accounts where the service supports them.
2. Remove SPNs that are no longer used:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -ServicePrincipalNames @{ Remove = '<SPN>' }
   ```
3. For the rest, set a managed random password of at least 30 characters, allow AES only (`Set-ADUser -KerberosEncryptionType AES128, AES256`), and take them out of highly privileged groups such as Domain Admins (ASD, CISA and NSA; ISM-1940).
4. Exclude reviewed accounts with `ADSEC.Exclusions`.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1832, ISM-1932, ISM-1795)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: privileged accounts with an SPN (vuln_spn_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_spn_priv)

- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Kerberoasting (T1558.003)](https://attack.mitre.org/techniques/T1558/003/)
- [Microsoft Learn: Service principal names](https://learn.microsoft.com/windows/win32/ad/service-principal-names)

<!--- Results --->
%TestResult%
