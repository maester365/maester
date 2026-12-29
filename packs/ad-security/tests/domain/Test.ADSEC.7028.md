With a single writable domain controller, its failure stops sign-ins, changes and Group Policy for the whole domain, and its loss leaves only backups to rebuild from, which is the slowest and riskiest kind of recovery. A second writable domain controller keeps the domain running and holds a current copy of the directory. Read-only domain controllers do not count, because they cannot take changes or hold the operations master roles.

This check counts the enabled domain controller accounts of the connected domain that are not read-only.

#### Remediation action

Promote at least one more writable domain controller, ideally in a different site or on a different host, and check that it replicates. Keep backups of both (`ADSEC.7021`).

#### Related links

- [Microsoft Learn: Active Directory forest recovery guide](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/forest-recovery-guide/ad-forest-recovery-guide)

<!--- Results --->
%TestResult%
