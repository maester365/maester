Every Windows computer has a built-in local administrator account. If its password is the same on many computers, or never changes, one compromised computer gives an attacker administrator rights on all the others. Windows LAPS (and the older Microsoft LAPS) sets a unique random password on each computer, rotates it, and stores it in Active Directory where only chosen administrators can read it (`ADSEC.4011`). ASD, CISA and NSA recommend LAPS for this; the ASD ISM asks for local administrator credentials to be long, unique, unpredictable, random and managed (ISM-1685, ISM-1795, ISM-1954), and the CIS benchmark asks member servers to back the password up to Active Directory or Microsoft Entra ID (18.9.26.1).

This check fails when neither LAPS version is in the schema. Otherwise it lists enabled Windows computers, other than domain controllers, that have signed in within `ADSEC.InactiveDays` (45 days by default) and have no LAPS password expiry time in Active Directory, or one more than 7 days past. A password past its expiry means LAPS is not running or not applying its policy on that computer. Computers that back up to Microsoft Entra ID show as having no password; exclude them.

#### Remediation action

1. Deploy Windows LAPS: update the schema (`Update-LapsADSchema`), grant computers the right to update their passwords (`Set-LapsADComputerSelfPermission`), and turn it on with Group Policy or Intune for every OU that holds computers.
2. For each listed computer, check that the LAPS policy applies and look at the LAPS event log on the computer.
3. Limit who can read the passwords (`ADSEC.4011`).

#### Related links

- [Microsoft Learn: Windows LAPS overview](https://learn.microsoft.com/windows-server/identity/laps/laps-overview)
- [Microsoft Learn: Configure policy settings for Windows LAPS](https://learn.microsoft.com/windows-server/identity/laps/laps-management-policy-settings)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1685, ISM-1795, ISM-1954)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (18.9.26.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Valid Accounts: Local Accounts (T1078.003)](https://attack.mitre.org/techniques/T1078/003/)

<!--- Results --->
%TestResult%
