Pre-Windows 2000 Compatible Access has read access to user and group information throughout the domain, kept for applications from before Windows 2000. When Everyone or ANONYMOUS LOGON is a member (an option when the domain was created, and common in domains upgraded from Windows NT), unauthenticated users can list users, groups and other details, which helps attackers map the domain and pick targets.

This check fails when Everyone (S-1-1-0) or ANONYMOUS LOGON (S-1-5-7) is a member. Authenticated Users, the default member since Windows Server 2003, is not reported.

#### Remediation action

1. Remove the members, after checking that no old system (for example Windows NT 4.0 servers or old NAS devices) still relies on anonymous queries:
   ```powershell
   Remove-ADGroupMember -Identity 'Pre-Windows 2000 Compatible Access' -Members 'S-1-1-0', 'S-1-5-7'
   ```
2. Restart the domain controllers, or wait for the change to apply to new sessions.

#### Related links

- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)
- [ANSSI Active Directory checklist: "Pre-Windows 2000 Compatible Access" contains Anonymous (vuln_compatible_2000_anonymous)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_compatible_2000_anonymous)
- [ASD Information Security Manual (ISM-1846)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
