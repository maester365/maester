5.1.6.4 (L1) Ensure default cross-tenant access settings block outbound B2B direct connect

B2B direct connect lets your users work in another organisation's Teams shared channels without a guest account there. Outbound, it lets your users, and the data they share, reach any Microsoft Entra organisation that accepts them.

The default cross-tenant access settings apply to every external organisation that has no organisational settings of its own. The recommended state blocks outbound B2B direct connect by default, for all users and groups and for all applications. If your users need shared channels with a partner, add that partner under **Organizational settings** and allow direct connect there.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **External Identities** > **Cross-tenant access settings** and select **Default settings**.
3. Under **Outbound access settings**, select **Edit outbound defaults**.
4. On **B2B direct connect**, under **Users and groups** set **Access status** to **Block access** for **All users**, and under **External applications** set **Access status** to **Block access** for **All external applications**.
5. Select **Save**.

#### Related links

* [Microsoft Entra admin center - Cross-tenant access settings](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/CompanyRelationshipsMenuBlade/~/CrossTenantAccessSettings)
* [Cross-tenant access overview](https://learn.microsoft.com/entra/external-id/cross-tenant-access-overview)
* [B2B direct connect overview](https://learn.microsoft.com/entra/external-id/b2b-direct-connect-overview)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.6.4](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
