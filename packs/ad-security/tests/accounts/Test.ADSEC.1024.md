A fine-grained password policy (password settings object, PSO) replaces the domain password policy for the users and global groups it applies to. PSOs are meant to make the policy stricter for some accounts, but they are also created to make it weaker: shorter passwords or no lockout for service accounts, an application, or a group of users who complained. Accounts under a weaker PSO are the easiest to guess or spray, and `ADSEC.7022` does not see them, because it reads only the domain policy.

This check reads every PSO that applies to at least one user or group and compares four settings with both the domain password policy and the values `ADSEC.7022` expects:

| Setting | Expected | Source |
| --- | --- | --- |
| Minimum password length | 15 or more | NIST SP 800-63B-4; ASD, CISA and NSA; ISM-0421 |
| Enforce password history | 24 or more | CIS 1.1.1 |
| Store passwords using reversible encryption | Disabled | CIS 1.1.7; ISM-1840 |
| Account lockout threshold | 1 to 5 failed attempts | ASD, CISA and NSA; ISM-1403; CIS 1.2.2 |

Each row says whether the setting is weaker than the domain policy, than the guidance, or both. PSOs that apply to no one are named in a note; PSOs applied through groups where they do not take effect are reported by `ADSEC.1018`, and the effective policy of Tier 0 accounts by `ADSEC.3019`. Complexity is not compared, because NIST and the ASD ISM (ISM-2080) advise against composition rules. Reading PSOs needs Domain Admins rights by default; when the Password Settings Container cannot be read, the result is Investigate.

A service account that cannot use a long password is better replaced by a group managed service account (`ADSEC.1019`) than given a weak PSO. Where a PSO turns lockout off on purpose, for example for accounts that would otherwise be locked out by password spraying, exclude it with `ADSEC.Exclusions` for `ADSEC.1024` and monitor failed sign-ins instead.

#### Remediation action

1. Raise the settings of each PSO listed, for example:
   ```powershell
   Set-ADFineGrainedPasswordPolicy -Identity '<policy>' -MinPasswordLength 15 -PasswordHistoryCount 24 -ReversibleEncryptionEnabled $false -LockoutThreshold 5
   ```
2. Or remove the PSO from the users and groups it applies to, so they fall back to the domain policy, and delete it.
3. New settings apply at each user's next password change; ask the users concerned to change their passwords.

#### Related links
- [Microsoft Learn: Fine-grained password policies](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/fine-grained-password-policies)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-0421, ISM-1403, ISM-1840, ISM-2080)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.7)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.2.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Brute Force (T1110)](https://attack.mitre.org/techniques/T1110/)

<!--- Results --->
%TestResult%
