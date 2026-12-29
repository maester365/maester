Security updates for Windows are released every month, and most of them take effect only after a restart. A domain controller that has not been restarted for months, or has had nothing installed for months, is almost certainly missing fixes for flaws that attackers already exploit against domain controllers (Zerologon, PrintNightmare, Kerberos and Netlogon flaws). Domain controllers are often left alone because restarting them feels risky, which is exactly why they fall behind.

This check reads, through CIM, each domain controller's last restart time (`Win32_OperatingSystem.LastBootUpTime`) and the installation dates of its updates (`Win32_QuickFixEngineering.InstalledOn`). It lists domain controllers not restarted for more than 180 days, or whose newest installed update is more than 60 days old (two monthly release cycles, allowing for testing; the ASD ISM expects updates on servers within one month, or 48 hours when an exploit exists). It does not check which updates are missing. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Install the current cumulative update on each domain controller listed and restart it, one at a time, after confirming replication is healthy (`repadmin /replsummary`).
2. Put domain controllers on a monthly update and restart schedule, with enough of them that one can always be restarted.
3. Replace domain controllers on versions of Windows that no longer receive updates (`ADSEC.1012`).

#### Related links

- [Microsoft Learn: Best practices for securing Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/best-practices-for-securing-active-directory)
- [ASD Information Security Manual (ISM-1695)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ASD Information Security Manual (ISM-1696)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [MITRE ATT&CK: Exploitation of Remote Services (T1210)](https://attack.mitre.org/techniques/T1210/)

<!--- Results --->
%TestResult%
