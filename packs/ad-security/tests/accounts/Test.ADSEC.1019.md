A group managed service account (gMSA) is a service account whose password Active Directory generates and changes on its own, every 30 days by default: 240 random bytes that no person knows. Services, scheduled tasks and IIS application pools that run as a gMSA cannot have a weak or reused password, so their Kerberos service tickets cannot be cracked ("Kerberoasting"), and nobody has to remember to change the password.

This check fails when the domain has no enabled gMSA while user accounts run services, which it detects by a service principal name (SPN) on an enabled user account. It lists those accounts as the first candidates to move. A domain that already uses gMSAs passes, with a note of how many user accounts still hold SPNs (`ADSEC.2013` lists them and marks the privileged ones). A domain with no SPN on any user account also passes. Services that run as a user account without an SPN, such as most scheduled tasks, cannot be seen from the directory. If the forest has no KDS root key, which gMSAs need, the result says so.

#### Remediation action

1. If the forest has no KDS root key, create one (as an Enterprise Admin). Domain controllers start using it after 10 hours:
   ```powershell
   Add-KdsRootKey -EffectiveImmediately
   ```
2. For each service, create a gMSA that the servers running it may use:
   ```powershell
   New-ADServiceAccount -Name <name> -DNSHostName <name>.<domain> -PrincipalsAllowedToRetrieveManagedPassword <server or group> -KerberosEncryptionType AES256
   ```
3. On each server, install and test the account (`Install-ADServiceAccount`, `Test-ADServiceAccount`), move the service to it and its SPNs from the old user account to it, then disable the old account. Some applications cannot run as a gMSA; give their user accounts a managed random password of at least 30 characters and AES only.

ASD, CISA and NSA recommend creating every account that needs an SPN as a gMSA, and giving any that cannot be one a managed password of at least 30 characters.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)
- [Microsoft Learn: Create the Key Distribution Services KDS Root Key](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/create-the-key-distribution-services-kds-root-key)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Kerberoasting (T1558.003)](https://attack.mitre.org/techniques/T1558/003/)
- [ASD Information Security Manual (ISM-1619, ISM-1795)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
