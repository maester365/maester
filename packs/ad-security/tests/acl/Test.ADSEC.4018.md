Deleting an organizational unit deletes everything in it: users, computers, groups and the GPO links. Active Directory's **Protect object from accidental deletion** option adds an explicit permission denying Everyone the right to delete the OU or its subtree, so a mistaken delete fails until the option is cleared on purpose. Tools create new OUs with it set, but OUs created by scripts or older tools often lack it.

This check lists OUs without an explicit deny of Delete and Delete subtree to Everyone. OUs that Windows itself refuses to delete (system flag `FLAG_DISALLOW_DELETE`, set on the Domain Controllers OU) are left out: the option is usually clear on them, but they cannot be deleted anyway.

#### Remediation action

Turn the option on (Active Directory Users and Computers with Advanced Features, the OU's **Object** tab), or for every OU:

```powershell
Get-ADOrganizationalUnit -Filter * | Set-ADOrganizationalUnit -ProtectedFromAccidentalDeletion $true
```

Enable the Recycle Bin too (`ADSEC.7027`), so deleted objects can be restored whole.

#### Related links

- [Microsoft Learn: Set-ADOrganizationalUnit (ProtectedFromAccidentalDeletion)](https://learn.microsoft.com/powershell/module/activedirectory/set-adorganizationalunit)
- [MITRE ATT&CK: Data Destruction (T1485)](https://attack.mitre.org/techniques/T1485/)

<!--- Results --->
%TestResult%
