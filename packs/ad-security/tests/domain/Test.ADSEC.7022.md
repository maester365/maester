The domain password policy, set in the Default Domain Policy GPO and stored on the domain object, applies to every account that no fine-grained password policy covers. Short passwords and the absence of account lockout make password guessing and spraying practical; a short history or a minimum age of 0 lets users cycle back to an old password; reversible encryption stores passwords in a form that anyone with replication rights can recover.

This check reads the policy from the domain object and lists each setting that is weaker than current guidance:

| Setting | Expected | Source |
| --- | --- | --- |
| Minimum password length | 15 or more | NIST SP 800-63B-4; ASD, CISA and NSA; ISM-0421 |
| Enforce password history | 24 or more | CIS 1.1.1 |
| Minimum password age | 1 day or more | CIS 1.1.3 |
| Store passwords using reversible encryption | Disabled | CIS 1.1.7; ISM-1840 |
| Account lockout threshold | 1 to 5 failed attempts | ASD, CISA and NSA; ISM-1403; CIS 1.2.2 |
| Account lockout duration, and the counter reset | 15 minutes or more (locked until unlocked also passes) | CIS 1.2.1, 1.2.4 |

The maximum password age is shown but never fails: NIST and the ASD ISM advise against forced periodic changes, and Microsoft's baseline no longer sets one. Password complexity is not checked, because NIST and the ISM (ISM-2080) advise against composition rules. Microsoft's baseline uses a lockout threshold of 10; the stricter 5 follows ASD, CISA and NSA, and CIS. Fine-grained password policies are not covered: `ADSEC.3019` checks the effective policy of Tier 0 accounts.

#### Remediation action

1. Edit the Default Domain Policy GPO, under **Computer Configuration > Policies > Windows Settings > Security Settings > Account Policies**, or use PowerShell:
   ```powershell
   Set-ADDefaultDomainPasswordPolicy -Identity <domain> -MinPasswordLength 15 -PasswordHistoryCount 24 -MinPasswordAge 1.00:00:00 `
       -ReversibleEncryptionEnabled $false -LockoutThreshold 5 -LockoutDuration 00:15:00 -LockoutObservationWindow 00:15:00
   ```
2. A minimum length above 14 in the domain policy needs the **Relax minimum password length limits** setting on the domain controllers (Windows Server 2022 and later); fine-grained password policies accept it as they are.
3. Tell users before raising the minimum length: it applies at their next password change.

#### Related links

- [Microsoft Learn: Password policy](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/password-policy)
- [Microsoft Learn: Account lockout policy](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/account-lockout-policy)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-0421, ISM-1403, ISM-1840, ISM-2080)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.3)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.7)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.2.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.2.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [CIS Microsoft Windows Server 2025 Benchmark (1.2.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Brute Force (T1110)](https://attack.mitre.org/techniques/T1110/)

<!--- Results --->
%TestResult%
