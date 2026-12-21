The Default Domain Policy applies to every computer in the domain and the Default Domain Controllers Policy to every domain controller. A change to either can weaken security everywhere at once, or run code on every domain controller. They should change rarely and only under change control.

This check reads when each policy's version last changed in the directory (a change made through Group Policy Management) and reports edits within the change window, with the domain controller where they were made. Changes made only to the policy's files in SYSVOL are not seen here.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Review what changed (Group Policy Management, the GPO's Settings tab, or a GPO backup comparison) and who changed it.
2. Keep custom settings in separate GPOs, and leave the default policies for the account policies and the settings Microsoft documents for them.

#### Related links

- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)- [Microsoft Learn: ms-DS-Repl-Attribute-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replattributemetadata)

<!--- Results --->
%TestResult%
