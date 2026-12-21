Any account in the domain can ask for a Kerberos service ticket for any service principal name (SPN), and part of the ticket is encrypted with a key derived from the password of the account that holds the SPN. Copying the ticket and guessing the password offline (Kerberoasting) leaves no trace on the account and cannot be locked out. When the account is privileged, cracking one ticket gives control of the domain. Service accounts placed in Domain Admins or similar groups "to make it work", with old passwords and RC4 tickets, are the most common case.

This check lists enabled Tier 0 user accounts with `servicePrincipalName` set, with their password age and encryption types. `krbtgt`, computers and managed service accounts are left out: their passwords are long, random and changed automatically. `ADSEC.2013` lists every user account with an SPN for review.

ANSSI rates a privileged account with an SPN at its highest level. ASD, CISA and NSA ask for accounts with SPNs to have only the privileges they need and to be group Managed Service Accounts where possible.

#### Remediation action

1. Move the service to a group managed service account (gMSA), whose password is long and changed automatically:
   ```powershell
   New-ADServiceAccount -Name <name> -DNSHostName <name>.<domain> -PrincipalsAllowedToRetrieveManagedPassword <hosts group> -ServicePrincipalNames <SPN>
   ```
2. If the account must stay, take it out of the privileged groups and grant only the rights the service needs; or, if it is an administrator's account that does not run a service, remove the SPN:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -ServicePrincipalNames @{ Remove = '<SPN>' }
   ```
3. Until then, give it a long random password (25 characters or more), allow AES only, and change the password now.

#### Related links

- [ANSSI Active Directory checklist: privileged accounts with SPN (vuln_spn_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_spn_priv)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/group-managed-service-accounts/group-managed-service-accounts/group-managed-service-accounts-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Kerberoasting (T1558.003)](https://attack.mitre.org/techniques/T1558/003/)

<!--- Results --->
%TestResult%
