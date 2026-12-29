DES is a broken cipher: a Kerberos ticket encrypted with a DES key can be cracked quickly, giving the account's key. Windows has turned DES off by default since Windows 7 and Windows Server 2008 R2, so an account still set to use it either cannot sign in or forces DES to be turned back on somewhere.

This check lists enabled accounts with "Use Kerberos DES encryption types for this account" (`USE_DES_KEY_ONLY`, 0x200000 of `userAccountControl`), or whose `msDS-SupportedEncryptionTypes` allows a DES type.

#### Remediation action

1. Clear the DES-only flag and allow AES instead:
   ```powershell
   Set-ADAccountControl -Identity <sAMAccountName> -UseDESKeyOnly $false
   Set-ADUser -Identity <sAMAccountName> -KerberosEncryptionType AES128, AES256
   ```
2. Reset the account's password so AES keys are created.
3. Make sure no domain controller or client allows DES ("Network security: Configure encryption types allowed for Kerberos").

#### Related links

- [Microsoft Support: KB5021131 Managing the Kerberos protocol changes for CVE-2022-37966](https://support.microsoft.com/topic/kb5021131-how-to-manage-the-kerberos-protocol-changes-related-to-cve-2022-37966-fd837ac3-cdec-4e76-a6ec-86e67501407d)
- [Microsoft Learn: Network security: Configure encryption types allowed for Kerberos](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-configure-encryption-types-allowed-for-kerberos)
- [ANSSI Active Directory checklist: user accounts with weak Kerberos encryption (vuln_kerberos_properties_deskey)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_kerberos_properties_deskey)

<!--- Results --->
%TestResult%
