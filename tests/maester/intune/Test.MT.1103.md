MT.1103 checks the groups assigned to each Intune RBAC role. A group is protected if it belongs to a restricted management administrative unit or can be assigned a Microsoft Entra role.

The check fails if any group is unprotected, even when Microsoft Graph cannot read another group. The result lists those unreadable groups separately. If no unprotected group is found, a service error while reading a group returns Error and an access denial returns Skipped. If Graph cannot read the roles or their assignments, the check returns Error. A group that Graph cannot find (HTTP 404) is noted and excluded from the assessment. If all referenced groups are missing, the check is skipped.

When there are no role assignments or no assigned groups, the check passes and says what it found.

#### Remediation action

* Add unprotected groups to a restricted management administrative unit.

#### Related links

* [Restricted management administrative units in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/role-based-access-control/admin-units-restricted-management)

<!--- Results --->
%TestResult%
