Any domain user can request a service ticket for an account with a service principal name (SPN). Part of the ticket is encrypted with the account's key, so it can be cracked offline to recover the password ("Kerberoasting"). Tickets encrypted with RC4 use the account's NT hash and crack far faster than AES ones. A user account (rather than a computer or managed service account) usually has a human-chosen password, which makes it the main target.

This check lists enabled user accounts with an SPN whose `msDS-SupportedEncryptionTypes` does not include AES, including accounts where it is not set: for those, domain controllers issue RC4 tickets unless their own defaults have been changed. Microsoft is phasing out RC4 for Kerberos, so these accounts may also stop working when it is turned off.

#### Remediation action

1. Move services to group Managed Service Accounts where possible: their passwords are long and random.
2. Otherwise allow AES on the account, then reset its password so AES keys exist (accounts whose password predates the domain's move to Windows Server 2008 have none):
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -KerberosEncryptionType AES128, AES256
   Set-ADAccountPassword -Identity <sAMAccountName> -Reset
   ```
3. Give remaining service accounts passwords of 25 characters or more, and remove SPNs that are no longer used.

#### Related links

- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Kerberoasting (T1558.003)](https://attack.mitre.org/techniques/T1558/003/)
- [Microsoft Support: KB5021131 Managing the Kerberos protocol changes for CVE-2022-37966](https://support.microsoft.com/topic/kb5021131-how-to-manage-the-kerberos-protocol-changes-related-to-cve-2022-37966-fd837ac3-cdec-4e76-a6ec-86e67501407d)
- [ANSSI Active Directory checklist: service account encryption types (vuln_kerberos_properties_encryption)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_kerberos_properties_encryption)
- [ASD Information Security Manual (ISM-2010)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
