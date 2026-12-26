5.1.6.5 (L2) Ensure default cross-tenant access settings limit outbound B2B collaboration

Outbound B2B collaboration lets your users accept invitations to be guests in other Microsoft Entra organisations. By default they can join any organisation, and take data with them there.

The default cross-tenant access settings apply to every external organisation that has no organisational settings of its own. Two default states meet the recommendation:

* **Rights Management only:** users and groups are allowed, and the only allowed application is Microsoft Rights Management Services (`00000012-0000-0000-c000-000000000000`), so users can still open protected documents sent from other organisations.
* **All blocked:** all users and groups and all applications are blocked.

Allow B2B collaboration with the partners your users work with under **Organizational settings**. Users who are already guests elsewhere keep that access until it is reviewed, so plan the change with the teams that collaborate externally.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **External Identities** > **Cross-tenant access settings** and select **Default settings**.
3. Under **Outbound access settings**, select **Edit outbound defaults**.
4. On **B2B collaboration**, either allow **All users** and, under **External applications**, allow only **Microsoft Rights Management Services**, or block both **All users** and **All external applications**.
5. Select **Save**.

#### Related links

* [Microsoft Entra admin center - Cross-tenant access settings](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/CompanyRelationshipsMenuBlade/~/CrossTenantAccessSettings)
* [Configure cross-tenant access settings for B2B collaboration](https://learn.microsoft.com/entra/external-id/cross-tenant-access-settings-b2b-collaboration)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.6.5](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
