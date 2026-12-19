Checks for the two base **Windows Local Administrator Password Solution (Windows LAPS)** schema definitions used for Active Directory backup. When configured, Windows LAPS manages and rotates unique local administrator passwords. This reduces the risk that a password compromised on one device can be reused on others.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The check reads attribute definitions from the schema naming context, not values from computer objects. It passes when it finds both `msLAPS-Password` and `msLAPS-PasswordExpirationTime`. It reports the legacy Microsoft LAPS definitions (`ms-Mcs-AdmPwd` and `ms-Mcs-AdmPwdExpirationTime`) separately. A legacy-only or partial Windows LAPS pair does not pass. Legacy definitions can remain after migration, so their presence does not mean legacy clients are still active.

A pass confirms only that the base schema definitions are visible. It does not verify that they are linked to the computer class, that the encryption extensions are present, or that clients are backing up and rotating passwords. No password values are read. An organization that backs up only to Microsoft Entra ID does not need the Active Directory schema extension.

#### Remediation action

1. Confirm that Windows LAPS is intended to back up passwords to Active Directory and verify schema read access on the queried domain controller.
2. If the definitions are missing and AD backup is intended, follow Microsoft's [Windows LAPS deployment guide for Active Directory](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-windows-server-active-directory) to extend the schema.
3. Verify the deployment separately: confirm the intended backup and rotation policy, review encryption settings, limit password retrieval to authorized administrators, and monitor retrieval through your auditing process.
4. If legacy Microsoft LAPS is still in use, plan the [migration to Windows LAPS](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-migration).

#### Related links

- [Windows LAPS schema and rights extensions](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-technical-reference)

<!--- Results --->
%TestResult%
