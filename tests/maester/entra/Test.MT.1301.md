Microsoft has replaced application access policies with [RBAC for Applications](https://learn.microsoft.com/exchange/permissions-exo/application-rbac). An application access policy with `RestrictAccess` limits an app's mailbox permissions from Microsoft Entra ID to a set of mailboxes. RBAC for Applications grants the permission in Exchange Online instead, limited to a resource scope such as a management scope or an administrative unit.

This test fails when an app holds a mailbox permission in Microsoft Entra ID that a `RestrictAccess` policy limits, so the policy is the only thing keeping the app from every mailbox. The permissions are the ones [MT.1058](https://maester.dev/docs/tests/MT.1058) lists: the Microsoft Graph mail, mailbox settings, calendar and contact permissions, and `full_access_as_app` for Exchange Web Services (EWS). Each permission is matched on the API that defines it. The policy still limits these apps today, so this is a low-severity recommendation to move them to RBAC for Applications.

This test leaves out:

- Apps that no `RestrictAccess` policy limits. [MT.1058](https://maester.dev/docs/tests/MT.1058) fails those.
- A Microsoft Graph grant that [MT.1252](https://maester.dev/docs/tests/MT.1252) reports, because the app also holds that permission, or a narrower one it includes, through a scoped RBAC for Applications assignment.

An app role assignment on an app a policy limits, whose role the API does not define, is listed under **App Role Assignments Not Evaluated**. When nothing else fails, the result is marked for investigation instead of passing, and `Test-MtExoAppRbacCandidate` returns `$null`, so NUnit/JUnit exports ignore it instead of reporting a pass.

### What this test does not check

- Mailbox permissions that an application access policy can't restrict, such as `MailboxItem.Read.All`. This test does not report an app that holds one.
- Delegated permissions. Only application permissions (app role assignments) are read.
- Which mailboxes the policy's group contains, or whether it is the right group.
- An RBAC for Applications assignment with no resource scope. It does not leave a grant out, because the grant in Microsoft Entra ID is still limited only by the policy.

#### Remediation action

For each app listed in the result, follow Microsoft's migration steps from [RBAC for Applications](https://learn.microsoft.com/exchange/permissions-exo/application-rbac). First list the policies that apply to the app: `$FormatEnumerationLimit = 1000; Get-ApplicationAccessPolicy | Format-Table Identity, AppId, ScopeName, AccessRight -Wrap`. An app can have more than one `RestrictAccess` policy, and a `DenyAccess` policy blocks its mailboxes even when a `RestrictAccess` policy includes them, so the new scope must cover all of them. [New-ApplicationAccessPolicy](https://learn.microsoft.com/powershell/module/exchangepowershell/new-applicationaccesspolicy) explains how policies combine.

1. Get the distinguished name of each policy's group: `(Get-Group -Identity '<ScopeName>').DistinguishedName`. For a policy scoped to a single mailbox, use `Get-Recipient` instead.
2. Create one management scope for the app: `New-ManagementScope -Name '<scope name>' -RecipientRestrictionFilter "MemberOfGroup -eq '<distinguished name>'"`. Match a mailbox with `DistinguishedName -eq`, join the `RestrictAccess` groups with `-or` inside parentheses, and leave out each `DenyAccess` group with `-and -not (MemberOfGroup -eq '<distinguished name>')`. An app with only `DenyAccess` policies uses the `-not (...)` part alone. Only direct members of a group match, so for a group with nested groups, use a separate mail-enabled security group.
3. In [Enterprise applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/StartboardApplicationsMenuBlade/~/AppAppsPreview), select the app and copy its **Application ID** and **Object ID**. Create its service principal in Exchange Online: `New-ServicePrincipal -AppId <Application ID> -ObjectId <Object ID> -DisplayName '<name>'`.
4. For each permission in the result, assign the role from the Supported Application Roles table in Microsoft's documentation, with the scope: `New-ManagementRoleAssignment -App <Object ID> -Role 'Application Mail.Read' -CustomResourceScope '<scope name>'`. For `full_access_as_app`, the role is `Application EWS.AccessAsApp`. Autodiscover can't be accessed with RBAC application roles, so before revoking in step 6, confirm the app doesn't depend on Autodiscover.
5. Check the app with `Test-ServicePrincipalAuthorization -Identity <Object ID> -Resource '<mailbox>'` against a mailbox in the scope, one outside it, and one a `DenyAccess` policy covers (for an app with `RestrictAccess` policies, one in its group). On the rows for the roles you assigned in step 4, `InScope` must be `True` for the mailbox in the scope and `False` for the others. The change can take up to 2 hours to reach the app, so wait and confirm the app still works before step 6.
6. Revoke the permission in Microsoft Entra ID: in [Enterprise applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/StartboardApplicationsMenuBlade/~/AppAppsPreview), select the app and select **Permissions**. On the **Admin consent** tab, select **...** next to the permission, then **Revoke permission**.
7. Remove the policy once no app it names still holds a permission in Microsoft Entra ID that the policy limits, and tokens issued before step 6 have expired (60 to 90 minutes by default). A policy can name more than one app, or every app with `*`: `Remove-ApplicationAccessPolicy -Identity '<Identity>'`.

#### Related links

* [Role Based Access Control for Applications in Exchange Online - Microsoft Learn](https://learn.microsoft.com/exchange/permissions-exo/application-rbac)
* [Application access policy replacement notice - Microsoft Learn](https://learn.microsoft.com/powershell/module/exchangepowershell/new-applicationaccesspolicy)
* [Remove-ApplicationAccessPolicy - Microsoft Learn](https://learn.microsoft.com/powershell/module/exchangepowershell/remove-applicationaccesspolicy)
* [Review permissions granted to enterprise applications - Microsoft Learn](https://learn.microsoft.com/entra/identity/enterprise-apps/manage-application-permissions)

<!--- Results --->
%TestResult%
