Display specifiers (in `CN=DisplaySpecifiers,CN=Configuration`) control the Active Directory administrative consoles, including the entries on the right-click menu for users, computers and other objects. An entry can point to a registered extension (a CLSID) or directly to a program with its path. Anyone who can change display specifiers (Enterprise Admins by default) can add a menu entry that runs a program of their choice, on the administrator's own computer and with their rights, whenever they choose it: a way to catch administrator credentials or keep access.

This check lists `adminContextMenu` and `shellContextMenu` entries that start a program rather than a registered extension, apart from the "Manage" entry Windows adds for Remote Storage (`RsAdmin.msc`). Some management products add entries legitimately; confirm each and exclude reviewed display specifiers with `ADSEC.Exclusions`.

#### Remediation action

1. Remove entries you cannot explain, with ADSI Edit (Configuration partition, DisplaySpecifiers, the locale, the object) or `Set-ADObject -Remove`.
2. Check the program each entry points to, and who changed the display specifier.

#### Related links

- [Microsoft Learn: Admin-Context-Menu attribute](https://learn.microsoft.com/windows/win32/adschema/a-admincontextmenu)
- [Microsoft Learn: Display specifiers](https://learn.microsoft.com/windows/win32/ad/display-specifiers)
- [ANSSI Active Directory checklist: dangerous display specifiers (vuln_display_specifier)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_display_specifier)

<!--- Results --->
%TestResult%
