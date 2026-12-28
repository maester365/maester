Device code flow lets a user authenticate on a different device. An attacker can trick a user into entering a code that grants access to the attacker's session.

#### How this test works

The test looks for one enabled Conditional Access policy that blocks device code flow for all users and all resources. Report-only policies do not enforce the block. The test accepts a policy that also blocks authentication transfer. ScubaGear 2.0.0 compares the transfer method with the exact string `deviceCodeFlow`.

As in CISA.MS.AAD.3.1, the only exceptions Maester accepts are resolved users and groups in `GlobalSettings.EmergencyAccessAccounts` in `maester-config.json`. The table shows policies that otherwise match and lists any unapproved exclusions. A role exclusion, including a synchronization role, a guest exclusion, an excluded application or an application filter prevents that policy from qualifying.

An assignment to all users and resources can still apply to only some sign-ins. Maester also checks for limits on locations, platforms, devices, client types, and risk levels. ScubaGear 2.0.0 does not check these additional conditions for this rule.

CIS.M365.5.2.2.12 allows review of documented application exclusions. For example, Teams Rooms devices that register through device code flow can require an exclusion for the Device Registration Service. That policy does not meet this check. Review the impact on device registration before changing it.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), open **Entra ID** > **Conditional Access** > **Policies**.
2. Target all users and all resources. In **Conditions** > **Authentication flows**, select **Device code flow**. Set **Grant** to **Block access**.
3. Review the exclusions in the results. Declare only approved [emergency access accounts or groups](https://maester.dev/docs/configuration/emergency-access-accounts) in Maester. Resolve any other exceptions before enabling the policy.
4. Review the impact in report-only mode and verify emergency access before enabling the policy.

#### Related links

* [CISA SCuBA 2.0.0, MS.AAD.3.9v1](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/baselines/aad.md#msaad39v1)
* [ScubaGear device code flow evaluation](https://github.com/cisagov/ScubaGear/blob/v2.0.0/PowerShell/ScubaGear/Rego/AADConfig.rego#L855-L905)

<!--- Results --->
%TestResult%
