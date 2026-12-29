When an account is deleted, or a trust is removed, the permissions and group memberships that named it stay behind as bare SIDs. They grant nothing to anyone today, but they hide what a permission was for, make reviews harder, and come back to life if the SID does: an account restored from the Recycle Bin keeps its SID, and a domain that is trusted again brings its accounts back with every right they once had. Rights granted to a deleted administrator account are a typical leftover of this kind.

This check reads the owner and the explicit permissions of the domain object, every OU and every GPO, and lists SIDs that:

- belong to this domain but match no account (the account was deleted), or
- belong to a domain that is neither this domain, the forest root, nor a domain this domain has a trust with.

It also lists foreign security principals, the objects that stand for accounts of other domains in this domain's groups, whose domain is no longer trusted, with the groups they are still members of. SIDs of other domains that are trusted are not checked, because they cannot be resolved from here without contacting those domains. Inherited permissions are reported once, on the object where they are set. This is a clean-up list: its rows are not exploitable as they stand, so the check is rated Low.

#### Remediation action

1. For each SID, find out what it was: the Recycle Bin (`Get-ADObject -Filter "objectSid -eq '<SID>'" -IncludeDeletedObjects`), migration records, or the trust that was removed.
2. Remove the permissions that name it (`dsacls <DN> /R <SID>`, or **Advanced Security Settings**), and make Domain Admins the owner where it owns an object. For GPOs, use **Delegation** in Group Policy Management.
3. Remove foreign security principals of domains no longer trusted from the groups listed, then delete them.

#### Related links

- [Microsoft Learn: Security identifiers](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-identifiers)
- [Microsoft Learn: Foreign-Security-Principal class](https://learn.microsoft.com/windows/win32/adschema/c-foreignsecurityprincipal)

<!--- Results --->
%TestResult%
