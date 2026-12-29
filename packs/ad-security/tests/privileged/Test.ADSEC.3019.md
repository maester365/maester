A privileged account's password is only as strong as the policy that applies to it. Each account gets either the domain's password policy (set in the Default Domain Policy GPO) or the fine-grained password policy (PSO) with the highest precedence among those applied to it or its global groups. A PSO with weaker settings, sometimes created for service accounts or a single application, can end up applying to administrators.

This check works out the effective policy of each enabled Tier 0 user account (from the constructed attribute `msDS-ResultantPSO`, or the domain policy when no PSO applies) and lists accounts whose policy allows passwords shorter than 15 characters or stores passwords with reversible encryption. Reading PSOs and `msDS-ResultantPSO` needs Domain Admins rights by default; accounts that cannot be checked are named, and make the result Investigate when nothing else is found.

The 15-character minimum follows NIST SP 800-63B-4 and ASD, CISA and NSA guidance for passwords used as a single factor. ANSSI rates a weak password policy on privileged accounts as grade 2. A fine-grained password policy accepts lengths above 14 as it is; the domain policy needs the "Relax minimum password length limits" setting for that, as Microsoft documents. Complexity is not checked: NIST SP 800-63B-4 and the ASD ISM (ISM-2080) advise against composition rules, because they make passwords harder to remember without making them much harder to guess; length matters more.

#### Remediation action

1. Create a fine-grained password policy for administrators (minimum length 15 or more, reversible encryption off), and apply it to a global security group that contains them:
   ```powershell
   New-ADFineGrainedPasswordPolicy -Name 'Tier 0' -Precedence 10 -MinPasswordLength 15 -ReversibleEncryptionEnabled $false
   Add-ADFineGrainedPasswordPolicySubject -Identity 'Tier 0' -Subjects '<Tier 0 global group>'
   ```
2. Or remove the weaker PSO from the administrators it applies to.
3. Have the administrators change their passwords, so the new policy takes effect.

#### Related links
- [Microsoft Learn: Fine-grained password policies](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/fine-grained-password-policies)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Minimum password length](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/minimum-password-length)
- [ASD Information Security Manual (ISM-0421, ISM-2080)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (1.1.4)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [ANSSI Active Directory checklist: privileged group members with a weak password policy (vuln_privileged_members_password)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_privileged_members_password)
- [MITRE ATT&CK: Brute Force (T1110)](https://attack.mitre.org/techniques/T1110/)

<!--- Results --->
%TestResult%
