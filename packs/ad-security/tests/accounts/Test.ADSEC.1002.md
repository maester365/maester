An account with "Store password using reversible encryption" (`ENCRYPTED_TEXT_PWD_ALLOWED`, value 0x80 of `userAccountControl`) has its password kept in a form that can be decrypted back to the clear text. Anyone who can read the domain database, from a backup or by replication, gets these passwords in the clear. The setting is only needed by a few old protocols, such as CHAP and HTTP Digest authentication.

This check lists enabled user and computer accounts with the flag. The password is stored reversibly from its next change, so a flagged account may hold one already; for a computer, that happens within a month, when it changes its password automatically.

#### Remediation action

1. Confirm that no application still needs reversible encryption for the account.
2. Clear the flag, then reset the password so the stored reversible copy is replaced:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -AllowReversiblePasswordEncryption $false
   Set-ADAccountPassword -Identity <sAMAccountName> -Reset
   ```
3. Check the domain and fine-grained password policies too: a policy can turn on reversible encryption for every account it applies to. Microsoft recommends keeping the setting disabled.

#### Related links

- [Microsoft Learn: Store passwords using reversible encryption](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/store-passwords-using-reversible-encryption)
- [ANSSI Active Directory checklist: privileged accounts with a reversibly stored password (vuln_reversible_password_priv_uac)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_reversible_password_priv_uac)
- [MITRE ATT&CK: OS Credential Dumping: DCSync (T1003.006)](https://attack.mitre.org/techniques/T1003/006/)
- [MITRE ATT&CK: OS Credential Dumping: NTDS (T1003.003)](https://attack.mitre.org/techniques/T1003/003/)
- [ASD Information Security Manual (ISM-1840)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.7)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
