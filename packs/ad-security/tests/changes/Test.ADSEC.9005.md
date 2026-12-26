Each class in the schema has a default security descriptor (`defaultSecurityDescriptor`) that every new object of that class receives. Changing it, for example to grant an attacker-controlled account full control of every new user or computer, is a quiet, forest-wide way to keep access: the permission appears on each object as it is created, and nothing changes on existing objects. Schema upgrades (preparing the forest for a new Windows Server version, Exchange and other products) also change default descriptors.

This check lists classes whose default security descriptor changed within the change window, other than when the class was created.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Check whether a schema upgrade or product installation ran at the time of each change.
2. If not, compare the class's `defaultSecurityDescriptor` with its value in a clean forest of the same schema version, and restore it.
3. Review the permissions on objects of that class created since the change.

#### Related links

- [Microsoft Learn: Default-Security-Descriptor attribute](https://learn.microsoft.com/windows/win32/adschema/a-defaultsecuritydescriptor)- [Microsoft Learn: ms-DS-Repl-Attribute-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replattributemetadata)

<!--- Results --->
%TestResult%
