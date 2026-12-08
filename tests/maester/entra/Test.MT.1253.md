At least one enabled Conditional Access policy should require risk remediation for all users when user risk is high.

Microsoft Entra ID Protection raises a user's risk when it sees signs of a compromised account, such as leaked credentials or password spray. The **Require risk remediation** grant control lets users fix that risk themselves: users with a password change it after MFA, and passwordless users have their sessions revoked and sign in again. The older **Require password change** control (MT.1013) leaves passwordless users without a way to remediate, so MT.1013 is skipped when this check passes.

This check passes when an enabled policy includes **All users**, targets **All resources**, covers user risk **High** and requires risk remediation, with no platform, location, device-filter or sign-in risk conditions. Set the `MinimumUserRiskLevel` parameter to `medium` or `low` to require those levels too. The policy may exclude only **Guest or external users** and your emergency access accounts, which come from the `EmergencyAccessAccounts` setting or, without it, are detected as in MT.1005.

#### Remediation action

1. In **Entra ID**, navigate to **Conditional Access** > **[Policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)**.
2. Select **New policy**, or open the Microsoft-managed risk remediation policy if your tenant has one.
3. Under **Users**, include **All users** and exclude your emergency access accounts. List them in `EmergencyAccessAccounts` in `maester-config.json`. Remove other user, group and role exclusions; to leave out guests, exclude **Guest or external users** instead of individual accounts.
4. Under **Target resources**, include **All resources (formerly 'All cloud apps')**.
5. Leave **Platform**, **Location**, **Device filter** and **Sign-in risk** conditions unconfigured. If you configure platforms or locations, select **All**.
6. Under **Conditions** > **User risk**, set **Configure** to **Yes** and select **High**.
7. Under **Grant**, select **Grant access** and **Require risk remediation**. **Require authentication strength** and **Sign-in frequency - Every time** are selected automatically.
8. Review the impact in **Report-only** mode, then set **Enable policy** to **On** and click **Save**.
9. If an existing policy requires **Require password change** for user risk, replace it with this policy.

#### Related links

* [Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Require remediation for risky users](https://learn.microsoft.com/entra/identity/conditional-access/policy-risk-based-user#require-risk-remediation)
* [Require risk remediation control](https://learn.microsoft.com/entra/id-protection/concept-identity-protection-policies#require-risk-remediation-control)
* [Remediate risks and unblock users](https://learn.microsoft.com/entra/id-protection/howto-identity-protection-remediate-unblock)
* [Microsoft-managed Conditional Access policies](https://learn.microsoft.com/entra/identity/conditional-access/managed-policies)

<!--- Results --->
%TestResult%
