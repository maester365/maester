Checks whether the base **Windows Local Administrator Password Solution (Windows LAPS)** schema is ready for Active Directory backup. When configured, Windows LAPS manages and rotates unique local administrator passwords, reducing the risk that a password compromised on one device can be reused on others.

#### Control type

**Preventive** — checks a prerequisite for the control, not whether the control is deployed.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The report shows the Active Directory backup schema status for **Windows LAPS** and **legacy Microsoft LAPS** separately:

- **Base schema ready:** both definitions for that variant were visible.
- **Incomplete base schema:** only one definition was visible.
- **Schema not detected:** neither definition was visible to the querying account.

The individual definitions appear below the statuses as evidence:

- **Windows LAPS** — `msLAPS-Password` and `msLAPS-PasswordExpirationTime`. Only this pair determines the verdict.
- **Legacy Microsoft LAPS** — `ms-Mcs-AdmPwd` and `ms-Mcs-AdmPwdExpirationTime`. These can remain after migration and do not prove legacy clients are active.

A pass does not verify computer class links, encryption extensions, client policy, backup, or rotation. No password values are read. Microsoft Entra ID–only backup does not need the Active Directory schema extension.

#### Remediation action

1. Confirm that Windows LAPS is intended to back up passwords to Active Directory and verify schema read access on the queried domain controller.
2. If the definitions are missing and AD backup is intended, follow Microsoft's [Windows LAPS deployment guide for Active Directory](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-windows-server-active-directory) to extend the schema.
3. Verify the deployment separately: confirm the intended backup and rotation policy, review encryption settings, limit password retrieval to authorized administrators, and monitor retrieval through your auditing process.
4. If legacy Microsoft LAPS is still in use, plan the [migration to Windows LAPS](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-scenarios-migration).

#### Related links

- [Windows LAPS schema and rights extensions](https://learn.microsoft.com/en-us/windows-server/identity/laps/laps-technical-reference)

<!--- Results --->
%TestResult%
