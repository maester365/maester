A read-only domain controller (RODC) is meant for places where it cannot be physically secured, so it only stores the passwords that its Password Replication Policy allows. If a privileged account's password has been cached on an RODC, anyone who compromises that RODC, for example by stealing it, can extract the password and take over the domain.

This check reads each RODC's `msDS-RevealedList` (the accounts whose secrets it has received) and lists Tier 0 accounts in it. Reading this attribute needs high privileges; if it cannot be read, the result is Investigate.

#### Remediation action

1. Reset the password of each listed account; for a computer account, reset it from the computer.
2. Fix the RODC's Password Replication Policy so privileged accounts cannot be cached (see `ADSEC.3017`): add their groups to the Denied list.
3. Find out why the password was cached: usually a privileged account signed in at the branch site, or the Allowed list is too broad.

#### Related links

- [Microsoft Learn: Get-ADDomainControllerPasswordReplicationPolicyUsage](https://learn.microsoft.com/powershell/module/activedirectory/get-addomaincontrollerpasswordreplicationpolicyusage)
- [MITRE ATT&CK: OS Credential Dumping: NTDS (T1003.003)](https://attack.mitre.org/techniques/T1003/003/)
- [ANSSI Active Directory checklist: privileged accounts revealed on RODCs (vuln_rodc_priv_revealed)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_priv_revealed)

<!--- Results --->
%TestResult%
