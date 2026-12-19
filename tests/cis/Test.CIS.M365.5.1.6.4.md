5.1.6.4 (L1) Ensure default cross-tenant access settings block outbound B2B direct connect

B2B direct connect lets users join Microsoft Teams shared channels in another Microsoft Entra organization with their home account, without a guest account. The outbound settings control whether the organization's users can do this.

The default cross-tenant access settings must block outbound B2B direct connect for all users and groups and for all external applications. Organizational settings, which allow specific partner organizations, are not evaluated.

#### Rationale

In an external shared channel, the host organization's policies apply, and the user's home tenant has no audit logs of the user's activity. Information shared there is largely outside the organization's control. Blocking outbound B2B direct connect by default limits users to shared channels in partner organizations that administrators have approved.

#### Impact

This is the default configuration, so it has no impact unless the default was changed. In that case, users lose access to external shared channels in organizations that no organizational setting allows.

#### Remediation action

If the default was changed to allow access, add an organizational setting for each approved partner organization first. Sign-in logs show which external organizations users connect to.

1. Navigate to [Microsoft Entra admin center](https://entra.microsoft.com).
2. Expand **Entra ID** > **External Identities** and select **Cross-tenant access settings**.
3. Select the **Default settings** tab.
4. Under **Outbound access settings**, select **Edit outbound defaults**.
5. Select the **B2B direct connect** tab.
6. Select **Users and groups**, set **Access status** to **Block access** and **Applies to** to **All users**.
7. Select **External applications**, set **Access status** to **Block access** and **Applies to** to **All external applications**.
8. Select **Save**.

##### PowerShell

The request replaces the current B2B direct connect outbound settings, so save them first.

```powershell
Connect-MgGraph -Scopes 'Policy.ReadWrite.CrossTenantAccess'
$Uri = 'https://graph.microsoft.com/v1.0/policies/crossTenantAccessPolicy/default'
$Block = @{
    usersAndGroups = @{
        accessType = 'blocked'
        targets    = @(@{ target = 'AllUsers'; targetType = 'user' })
    }
    applications   = @{
        accessType = 'blocked'
        targets    = @(@{ target = 'AllApplications'; targetType = 'application' })
    }
}
$Body = @{ b2bDirectConnectOutbound = $Block } | ConvertTo-Json -Depth 5
Invoke-MgGraphRequest -Method PATCH -Uri $Uri -Body $Body
```

#### Related links

* [Microsoft Entra admin center - Cross-tenant access settings](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/CompanyRelationshipsMenuBlade/~/CrossTenantAccessSettings)
* [Cross-tenant access overview](https://learn.microsoft.com/entra/external-id/cross-tenant-access-overview)
* [B2B direct connect overview](https://learn.microsoft.com/entra/external-id/b2b-direct-connect-overview)
* [crossTenantAccessPolicyConfigurationDefault resource type](https://learn.microsoft.com/graph/api/resources/crosstenantaccesspolicyconfigurationdefault)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.6.4](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
