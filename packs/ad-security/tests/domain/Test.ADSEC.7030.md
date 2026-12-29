Two kinds of schema extension create risks for every object of a class:

- **The Java classes** (RFC 2713, `javaContainer`, `javaObject`, `javaNamingReference` and others) let Java objects and references to remote code be stored in the directory. Java applications that look objects up over LDAP can be made to download and run code from such entries, as in the 2021 JNDI attacks. Few environments still use them.
- **A permissive default security descriptor.** Each class's `defaultSecurityDescriptor` becomes the starting permissions of every new object of that class. A class that gives Everyone, Authenticated Users, Domain Users or Domain Computers full control, write, permission or ownership changes, or the right to create any child object, hands that control to everyone for every such object.

This check lists the Java classes, and classes whose default security descriptor grants those rights to those groups. Windows' own grants of create all child objects are left out, because they are needed: Authenticated Users on the DNS zone classes (secure dynamic update) and the WMI filter classes, and Domain Computers on the TPM information container. Any other right on those classes is still listed. Schema changes cannot be undone, but classes can be made defunct, and default security descriptors can be corrected.

#### Remediation action

1. For the Java classes, confirm no application uses them, then remove any objects of those classes; make the classes defunct if your change process allows it, and keep Java applications that use LDAP up to date.
2. For a permissive default security descriptor, find which product added the class, correct `defaultSecurityDescriptor` as a Schema Admin, and fix the permissions of objects already created.

#### Related links

- [RFC 2713: Schema for representing Java objects in an LDAP directory](https://www.rfc-editor.org/rfc/rfc2713)
- [Microsoft Learn: Default-Security-Descriptor attribute](https://learn.microsoft.com/windows/win32/adschema/a-defaultsecuritydescriptor)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
