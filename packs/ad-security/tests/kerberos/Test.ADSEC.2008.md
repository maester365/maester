When a privileged user signs in to a server that is trusted for delegation, the server can act as that user elsewhere in the network. An attacker in control of such a server, or of an account with constrained or resource-based delegation, can then impersonate the administrator. Marking the account "Account is sensitive and cannot be delegated" (`NOT_DELEGATED`, 0x100000 of `userAccountControl`), or adding it to the Protected Users group, stops this.

This check lists enabled Tier 0 user accounts (members of the groups Active Directory protects, plus the built-in Administrator) that have neither protection.

#### Remediation action

1. Mark each account sensitive:
   ```powershell
   Set-ADAccountControl -Identity <sAMAccountName> -AccountNotDelegated $true
   ```
2. Add administrators' personal accounts to Protected Users, after testing: members cannot use NTLM, DES or RC4, and their sign-ins are not cached. Do not add service accounts or computer accounts.

#### Related links

- [Microsoft Learn: Protected Users security group](https://learn.microsoft.com/windows-server/security/credentials-protection-and-management/protected-users-security-group)
- [Microsoft Learn: Securing privileged access - account protections](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1620)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
