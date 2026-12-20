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

For each app listed in the result, follow Microsoft's migration steps from [RBAC for Applications](https://learn.microsoft.com/exchange/permissions-exo/application-rbac). They reuse the policy's group as the scope. Only direct members of a group are matched, so if a policy's group contains nested groups, add their members or use another scope.

1. Find every policy that applies to the app, and its group or mailbox: `Get-ApplicationAccessPolicy | Format-Table Identity, AppId, ScopeName, AccessRight`. An app can have more than one `RestrictAccess` policy, and a `DenyAccess` policy blocks the app from its mailboxes even when a `RestrictAccess` policy includes them. Build the scope from all of them in steps 2 and 3, before you remove the permission in step 7.
2. Get the distinguished name of each policy's group: `(Get-Group -Identity '<ScopeName>').DistinguishedName`. A policy can also be scoped to a single mailbox. If `Get-Group` finds no group, get the mailbox's instead: `(Get-Recipient -Identity '<ScopeName>').DistinguishedName`.
3. Create one management scope that matches every `RestrictAccess` group or mailbox and leaves out every `DenyAccess` one. Match a group with `MemberOfGroup -eq '<distinguished name>'` and a mailbox with `DistinguishedName -eq '<distinguished name>'`. Join the `RestrictAccess` ones with `-or`, and leave out each `DenyAccess` one with `-and -not (...)`. For one group: `New-ManagementScope -Name '<scope name>' -RecipientRestrictionFilter "MemberOfGroup -eq '<distinguished name>'"`. For two groups and a denied mailbox: `New-ManagementScope -Name '<scope name>' -RecipientRestrictionFilter "(MemberOfGroup -eq '<group 1 DN>' -or MemberOfGroup -eq '<group 2 DN>') -and -not (DistinguishedName -eq '<denied mailbox DN>')"`.
4. In the Microsoft Entra admin center, open [Enterprise applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/StartboardApplicationsMenuBlade/~/AppAppsPreview), select the app and copy its **Application ID** and **Object ID**. Then create the app's service principal in Exchange Online: `New-ServicePrincipal -AppId <Application ID> -ObjectId <Object ID> -DisplayName '<name>'`.
5. For each permission in the result, assign the Exchange application role that grants it, from the Supported Application Roles table in Microsoft's documentation, with the scope: `New-ManagementRoleAssignment -App <Object ID> -Role 'Application Mail.Read' -CustomResourceScope '<scope name>'`. For `full_access_as_app`, the role with the same access is `Application EWS.AccessAsApp`, which the table describes as Exchange Web Services with full access to all mailboxes. Microsoft is retiring EWS in Exchange Online, so check whether the app still needs it.
6. Check the app against a mailbox in the scope, one outside it, and, for each `DenyAccess` policy, a mailbox it covers that a `RestrictAccess` group or mailbox also includes: `Test-ServicePrincipalAuthorization -Identity <Object ID> -Resource <mailbox>`. `InScope` must be `False` for each of those `DenyAccess` mailboxes.
7. Remove the permission in Microsoft Entra ID. In [Enterprise applications](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/StartboardApplicationsMenuBlade/~/AppAppsPreview), select the app and select **Permissions**. On the **Admin consent** tab, select **...** next to the permission, then **Revoke permission**. Until you do, the app keeps the permission from Microsoft Entra ID alongside the scoped one.
8. Remove each policy only after no app it limits still relies on it. A policy can name more than one app, and one created with `-AppId *` applies to every app. For each of those apps, check the **Admin consent** tab from step 7 for any mailbox permission from Microsoft Entra ID that the policy limits, including one this result leaves out, such as a grant [MT.1252](https://maester.dev/docs/tests/MT.1252) reports, and move or revoke it as in steps 1 to 7. Then remove the policy: `Remove-ApplicationAccessPolicy -Identity <Identity>`. The change can take up to 30 minutes to take effect.

#### Related links

* [Role Based Access Control for Applications in Exchange Online - Microsoft Learn](https://learn.microsoft.com/exchange/permissions-exo/application-rbac)
* [Application access policy replacement notice - Microsoft Learn](https://learn.microsoft.com/powershell/module/exchangepowershell/new-applicationaccesspolicy)
* [Remove-ApplicationAccessPolicy - Microsoft Learn](https://learn.microsoft.com/powershell/module/exchangepowershell/remove-applicationaccesspolicy)
* [Review permissions granted to enterprise applications - Microsoft Learn](https://learn.microsoft.com/entra/identity/enterprise-apps/manage-application-permissions)

<!--- Results --->
%TestResult%
