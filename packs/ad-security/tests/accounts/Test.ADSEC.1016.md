A group managed service account (gMSA) gets a new password from the domain controllers every `msDS-ManagedPasswordInterval` days (30 by default), when a host that is allowed to use it asks for the password. A gMSA whose password is much older than its interval is either no longer used by anything, or rotation is broken, for example because of a problem with the Key Distribution Service root key. In both cases a password that was retrieved once keeps working.

This check lists enabled gMSAs whose password is older than twice their interval (at least 60 days). With the default 30-day interval this is stricter than ANSSI, which flags managed service accounts whose password is more than 90 days old.

#### Remediation action

1. Find which hosts are allowed to retrieve the password (`PrincipalsAllowedToRetrieveManagedPassword`), and whether any still use the account.
2. Disable or remove gMSAs that are no longer used:
   ```powershell
   Remove-ADServiceAccount -Identity <name>
   ```
3. For gMSAs in use, check the KDS root key and the "Microsoft-Windows-Kerberos-Key-Distribution-Center" events on the domain controllers.

#### Related links

- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)
- [Microsoft Learn: ms-DS-ManagedPasswordInterval attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-managedpasswordinterval)
- [ANSSI Active Directory checklist: managed service accounts with a password unchanged for more than 90 days (vuln_password_change_msa_no_change_90)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_msa_no_change_90)

<!--- Results --->
%TestResult%
