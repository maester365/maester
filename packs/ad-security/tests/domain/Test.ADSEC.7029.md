The domain object's `wellKnownObjects` and `otherWellKnownObjects` attributes tell Windows where its standard containers are: where new users and computers go when no location is given (for example computers joined with the default machine account quota), where Managed Service Accounts are created, the System and Program Data containers, and others. If an entry points to an object that was deleted or renamed away, the tools and processes that rely on it fail, and new objects may be created where nobody expects them.

This check lists entries that point to a deleted object or an object that cannot be found. Redirecting the Users and Computers containers to OUs with `redirusr` and `redircmp` is what Microsoft recommends, so that new accounts receive Group Policy; it is not a failure here, but the result notes it, because whoever controls the target OU controls every account created there.

Some tools flag any redirection. This check follows Microsoft's guidance instead.

#### Remediation action

1. Point the entry back at an existing container: for Users and Computers use `redirusr <OU DN>` or `redircmp <OU DN>`; for other entries, restore the deleted container (Recycle Bin, `ADSEC.7027`) or set the value back with ADSI Edit.
2. For redirected containers, check that only Tier 0 administrators can create objects in, change the permissions of or own the target OUs.

#### Related links

- [Microsoft Learn: Redirect the users and computers containers in Active Directory domains](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/redirect-users-computers-containers)
- [Microsoft Learn: Well-Known-Objects attribute](https://learn.microsoft.com/windows/win32/adschema/a-wellknownobjects)
- [Microsoft Learn: ms-DS-Other-Well-Known-Objects attribute](https://learn.microsoft.com/windows/win32/adschema/a-otherwellknownobjects)

<!--- Results --->
%TestResult%
