Microsoft Entra Kerberos lets Microsoft Entra ID issue Kerberos tickets for an Active Directory domain: it is what makes FIDO2 security key and Windows Hello for Business cloud Kerberos trust sign-in work for on-premises resources. Setting it up creates a read-only domain controller object, `AzureADKerberos`, in the Domain Controllers OU, and a disabled account, `krbtgt_AzureAD`, whose key Entra ID uses to encrypt the partial ticket-granting tickets it issues. Domain controllers exchange those for full tickets. Anyone who obtains the key, from a backup of a domain controller or from the directory database, can forge these tickets for the users the Entra Kerberos server is allowed to serve, until the key is rotated.

Microsoft recommends rotating the Entra Kerberos server key on the same schedule as the domain's own krbtgt key. ASD, CISA and NSA advise changing the krbtgt password every 6 months, and Maester's `AD-KRBTGT-01` checks the domain krbtgt account against 180 days, so this check fails when the `krbtgt_AzureAD` key is older than 180 days. Rotating the key resets the account's password, so its age is read from `pwdLastSet`. Accounts the Entra Kerberos server may serve are controlled by its password replication policy, checked by `ADSEC.3023`.

#### Remediation action

Rotate the key from a computer with the AzureADHybridAuthenticationManagement module, as a Domain Admin and a Hybrid Identity Administrator in Entra ID, then schedule it:

```powershell
Import-Module AzureADHybridAuthenticationManagement
Set-AzureADKerberosServer -Domain '<domain>' -CloudCredential (Get-Credential) -DomainCredential (Get-Credential) -RotateServerKey
```

Use only this cmdlet to rotate the key: changing the `krbtgt_AzureAD` password by any other means breaks Entra Kerberos sign-in.

#### Related links

- [Microsoft Learn: Enable passwordless security key sign-in to on-premises resources (rotating the Microsoft Entra Kerberos server key)](https://learn.microsoft.com/entra/identity/authentication/howto-authentication-passwordless-security-key-on-premises)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Golden Ticket (T1558.001)](https://attack.mitre.org/techniques/T1558/001/)

<!--- Results --->
%TestResult%
