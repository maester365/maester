**Store passwords using reversible encryption** makes Windows keep each password in a form that can be decrypted back to the clear-text password, instead of only as a hash. Anyone who obtains a copy of the directory database, or the right to replicate it (DCSync), then has every affected password in clear text. Set in a GPO linked to the domain, it is part of the domain password policy and applies to every domain account whose password changes; set elsewhere, it applies to local accounts on the computers the GPO reaches. It is only ever needed by old protocols such as CHAP and digest authentication.

This check reads the security template (`GptTmpl.inf`) of every GPO in SYSVOL and lists those that turn the setting on. Accounts that have reversible encryption set on themselves are reported by `ADSEC.1002`. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. In each GPO listed, go to **Computer Configuration > Policies > Windows Settings > Security Settings > Account Policies > Password Policy** and set **Store passwords using reversible encryption** to **Disabled**.
2. Passwords already stored this way stay recoverable until they change. Require a password change for the accounts whose passwords were set while the setting applied.

#### Related links

- [Microsoft Learn: Store passwords using reversible encryption](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/store-passwords-using-reversible-encryption)
- [MITRE ATT&CK: OS Credential Dumping: DCSync (T1003.006)](https://attack.mitre.org/techniques/T1003/006/)
- [MITRE ATT&CK: OS Credential Dumping: NTDS (T1003.003)](https://attack.mitre.org/techniques/T1003/003/)
- [ASD Information Security Manual (ISM-1840)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.7)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
