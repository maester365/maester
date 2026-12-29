Exchange Server, when installed in the default shared permissions model, grants its own groups wide rights in Active Directory. Exchange Windows Permissions can change the permissions of the domain object in older versions, which is enough to grant anyone the right to replicate every password (DCSync). Exchange Trusted Subsystem is a member of it, and Organization Management can change the membership of both. Microsoft reduced these rights in updates from 2019, but the groups keep powerful rights over users and groups, and many environments still hold the older grants.

This check lists user accounts that are direct or nested members of Exchange Windows Permissions, Exchange Trusted Subsystem or Organization Management and are not Tier 0. Computer accounts (the Exchange servers) and nested Exchange groups are expected members and not listed, but the servers should be protected as Tier 0. The check passes when the groups do not exist in the connected domain.

#### Remediation action

1. Remove user accounts that do not need to administer Exchange organisation-wide; use narrower Exchange role groups for day-to-day administration.
2. Make sure the Exchange servers have the 2019 and later security updates, which remove the `WriteDacl` grant on the domain object.
3. Consider Exchange's split permissions model, or Active Directory split permissions, which remove Exchange's rights over Active Directory objects.
4. Treat Exchange servers and the remaining members as Tier 0.

#### Related links

- [Microsoft Learn: Split permissions in Exchange Server](https://learn.microsoft.com/exchange/permissions/split-permissions/split-permissions)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
