5.1.6.5 (L2) Ensure default cross-tenant access settings limit outbound B2B collaboration

B2B collaboration lets users be invited to an external Microsoft Entra organization as guests and sign in to its applications. The outbound settings control whether the organization's users can do this. Microsoft Rights Management Services is the application users sign in to when they open email or documents that another organization encrypted with Microsoft Purview.

The default cross-tenant access settings must limit outbound B2B collaboration in one of these ways:

* **Rights Management only**: users and groups are allowed, and the only external application allowed is Microsoft Rights Management Services (`00000012-0000-0000-c000-000000000000`). This is the recommended state.
* **All blocked**: access is blocked for all users and groups and for all external applications.

Organizational settings, which allow specific partner organizations, are not evaluated.

#### Rationale

By default, users can accept a guest invitation from any Microsoft Entra organization and use their corporate identity there. Administrators then have no control over which organizations those identities are used with, and users have a path to move data into tenants the organization doesn't govern. Allowing only Microsoft Rights Management Services keeps that restriction while users can still open encrypted content they receive from other organizations.

#### Impact

Users can't use applications in external organizations as guests, and they lose that access where they're already guests, unless an organizational setting allows that organization. When all access is blocked, users also can't open email or documents that other organizations encrypt with Microsoft Purview. Allowing only specific applications requires Microsoft Entra ID P1 or P2. Identify current outbound access first and keep the list of approved partners up to date.

#### Remediation action

Before restricting access, add an organizational setting for each approved partner organization. Sign-in logs show which external organizations users access.

1. Navigate to [Microsoft Entra admin center](https://entra.microsoft.com).
2. Expand **Entra ID** > **External Identities** and select **Cross-tenant access settings**.
3. Select the **Default settings** tab.
4. Under **Outbound access settings**, select **Edit outbound defaults**.
5. Select the **B2B collaboration** tab.
6. To allow only Microsoft Rights Management Services:
   * Select **Users and groups**, set **Access status** to **Allow access**, and **Applies to** to **All users** or to selected users and groups.
   * Select **External applications**, set **Access status** to **Allow access** and **Applies to** to **Select external applications**.
   * Select **Add Microsoft applications**, enter the app ID `00000012-0000-0000-c000-000000000000` and select **Microsoft Rights Management Services**. Remove any other application listed.
7. Or, to block all access:
   * Select **Users and groups**, set **Access status** to **Block access** and **Applies to** to **All users**.
   * Select **External applications**, set **Access status** to **Block access** and **Applies to** to **All external applications**.
8. Select **Save**.

##### PowerShell

The request replaces the current B2B collaboration outbound settings, so save them first. To allow only Microsoft Rights Management Services:

```powershell
Connect-MgGraph -Scopes 'Policy.ReadWrite.CrossTenantAccess'
$Uri = 'https://graph.microsoft.com/v1.0/policies/crossTenantAccessPolicy/default'
$Outbound = @{
    usersAndGroups = @{
        accessType = 'allowed'
        targets    = @(@{ target = 'AllUsers'; targetType = 'user' })
    }
    applications   = @{
        accessType = 'allowed'
        targets    = @(@{ target = '00000012-0000-0000-c000-000000000000'; targetType = 'application' })
    }
}
$Body = @{ b2bCollaborationOutbound = $Outbound } | ConvertTo-Json -Depth 5
Invoke-MgGraphRequest -Method PATCH -Uri $Uri -Body $Body
```

To block all access, set both `accessType` values to `blocked`, with the targets `AllUsers` and `AllApplications`.

#### Related links

* [Microsoft Entra admin center - Cross-tenant access settings](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/CompanyRelationshipsMenuBlade/~/CrossTenantAccessSettings)
* [Cross-tenant access overview](https://learn.microsoft.com/entra/external-id/cross-tenant-access-overview)
* [Configure cross-tenant access settings for B2B collaboration](https://learn.microsoft.com/entra/external-id/cross-tenant-access-settings-b2b-collaboration)
* [crossTenantAccessPolicyConfigurationDefault resource type](https://learn.microsoft.com/graph/api/resources/crosstenantaccesspolicyconfigurationdefault)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.6.5](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
