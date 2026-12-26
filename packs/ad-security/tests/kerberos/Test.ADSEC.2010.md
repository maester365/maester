A Windows computer writes the Kerberos encryption types it supports to its own `msDS-SupportedEncryptionTypes`, based on the "Network security: Configure encryption types allowed for Kerberos" policy. For a domain controller, this shows whether it still accepts RC4 or DES. Both are weak: RC4 keys are the account's NT hash, and RC4 tickets are much faster to crack. Microsoft is phasing out RC4 for Kerberos.

This check lists domain controllers whose value includes DES or RC4.

#### Remediation action

1. Find what still uses RC4: the `Kerberos` events 4768 and 4769 on the domain controllers show the encryption type of each ticket.
2. Fix those accounts (allow AES and reset the password), then set the policy on the Domain Controllers OU to AES128 and AES256 only (plus "Future encryption types").
3. Confirm after a restart or policy refresh that the value no longer includes RC4 or DES.

#### Related links

- [Microsoft Learn: Network security: Configure encryption types allowed for Kerberos](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-configure-encryption-types-allowed-for-kerberos)
- [Microsoft Support: KB5021131 Managing the Kerberos protocol changes for CVE-2022-37966](https://support.microsoft.com/topic/kb5021131-how-to-manage-the-kerberos-protocol-changes-related-to-cve-2022-37966-fd837ac3-cdec-4e76-a6ec-86e67501407d)
- [ANSSI Active Directory checklist: DC and RODC supported encryption algorithms (vuln_dc_crypto)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dc_crypto)
- [CIS Microsoft Windows Server 2025 Benchmark (2.3.11.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
