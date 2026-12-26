`ms-DS-MachineAccountQuota` on the domain sets how many computer accounts each user may create; the default is 10. Together with the "Add workstations to domain" user right, which Authenticated Users hold by default, it lets any user create computer accounts. An attacker with any domain account can then get a second identity whose password they choose, with a service principal name, which several attacks need (for example resource-based constrained delegation abuse and some certificate attacks).

This check passes when the quota is 0. ASD, CISA and NSA recommend that unprivileged users cannot add computers to the domain, and ANSSI flags an unrestricted quota.

#### Remediation action

1. Delegate the right to create computer objects on specific OUs to the people or tools that join computers.
2. Set the quota to 0:
   ```powershell
   Set-ADDomain -Identity <domain> -Replace @{ 'ms-DS-MachineAccountQuota' = 0 }
   ```
3. Also limit "Add workstations to domain" to Administrators in the Default Domain Controllers Policy, as the CIS benchmark recommends; by default Authenticated Users hold it.

#### Related links

- [Microsoft Learn: Default limit to number of workstations a user can join to the domain](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/default-workstation-numbers-join-domain)
- [Microsoft Learn: ms-DS-MachineAccountQuota attribute](https://learn.microsoft.com/windows/win32/adschema/a-ms-ds-machineaccountquota)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ANSSI Active Directory checklist: unrestricted domain join (vuln_user_accounts_machineaccountquota)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_user_accounts_machineaccountquota)
- [ASD Information Security Manual (ISM-1842)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (2.2.5)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
