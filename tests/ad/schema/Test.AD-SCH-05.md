Checks for the two base **Windows LAPS** schema definitions, `msLAPS-Password` and `msLAPS-PasswordExpirationTime`, used for the Active Directory backup scenario. It reports the legacy Microsoft LAPS pair separately for migration planning. A legacy-only or partial Windows LAPS schema does not satisfy this check.

These definitions are prerequisites for using Windows LAPS to back up passwords to Active Directory. This is a schema check only. It does not check whether the definitions are linked to the computer class, whether encryption-specific extensions are present, or whether clients are configured, backing up or rotating passwords. It reads no password values. An organization that backs up only to Microsoft Entra ID does not need the Active Directory schema extension.

#### Remediation action

1. Confirm that Windows LAPS is intended to back up passwords to Active Directory and verify schema read access on the queried domain controller.
2. If the definitions are missing and AD backup is intended, follow Microsoft's [Windows LAPS deployment guide for Active Directory](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-windows-server-active-directory) to extend the schema. Review policies, password encryption, and permissions separately.
3. If legacy Microsoft LAPS is still in use, plan the [migration to Windows LAPS](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-migration).

#### Related links

- [Windows LAPS schema and rights extensions](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-technical-reference)

<!--- Results --->
%TestResult%
