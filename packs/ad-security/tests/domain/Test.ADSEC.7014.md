Any authenticated user can ask a computer's Print Spooler to send change notifications to another server, and the spooler then authenticates to that server as the computer account (the "printer bug"). Pointed at a domain controller, this hands an attacker the domain controller's authentication, to relay to AD CS web enrollment (`ADSEC.5014`) or LDAP, or to capture on a host with unconstrained delegation and turn into a ticket for the domain controller. The spooler has also had remote code execution flaws (PrintNightmare). Domain controllers do not need it unless they share printers, and Microsoft recommends turning it off on them.

This check reads the state of the Print Spooler service (`Spooler`) on each domain controller through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights there. Where the state cannot be read, it tries the spooler's named pipe (`\pipe\spoolss`) over SMB instead: an open pipe is reported, but a missing pipe proves nothing, because remote printing can use RPC over TCP instead (the default on recent Windows versions), so such a domain controller is named as unchecked. Domain controllers that cannot be checked make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Stop and disable the Print Spooler on each domain controller listed, for example with a GPO linked to the Domain Controllers OU (**Computer Configuration > Policies > Windows Settings > Security Settings > System Services > Print Spooler = Disabled**), or:
   ```powershell
   Stop-Service Spooler; Set-Service Spooler -StartupType Disabled
   ```
2. Pruning printers published in the directory (the spooler's other job on domain controllers) is then no longer done; it rarely matters.

#### Related links

- [Microsoft Learn: Domain controllers with the Print Spooler service available](https://learn.microsoft.com/defender-for-identity/security-assessment-print-spooler)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [MITRE ATT&CK: Forced Authentication (T1187)](https://attack.mitre.org/techniques/T1187/)
- [ASD Information Security Manual (ISM-1828)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [CIS Microsoft Windows Server 2025 Benchmark (5.1)](https://www.cisecurity.org/benchmark/microsoft_windows_server)

<!--- Results --->
%TestResult%
