An enabled Conditional Access policy should cover each eligible user when a Microsoft Entra role requires an authentication context for activation in Privileged Identity Management (PIM).

The order of configuration matters. If no policy targets the context, PIM requires multifactor authentication (MFA) as a fallback. This test passes with a reminder to finish configuring the policy. A disabled or report-only policy can remove that fallback without enforcing the intended control. An eligible user excluded from the policy also loses the fallback. Other sign-in requirements can still apply.

Maester checks each context against standalone policies and policy plan rules. Several enabled policies can cover different eligible users. A user does not yet hold the role being activated. If all enabled policies for the context target only roles, MT.1319 fails even when no user is currently eligible. The table shows the configured controls, which can include a compliant device or an authentication strength. A passing result does not guarantee MFA or a new prompt at each activation.

The test reports uncovered users, up to ten per role. It notes exclusions for resolved emergency access accounts and groups configured in `EmergencyAccessAccounts`. A condition such as location, platform, device or risk can limit when a policy applies. Review these cases and incomplete reads unless another policy proves coverage. The test checks Microsoft Entra directory roles only. PIM for Groups and Azure resource roles are outside its scope.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), open **Entra ID** > **Conditional Access** > **Authentication context** and identify the context used by the role.
2. As a Conditional Access Administrator, create or update a policy targeting that context. Include all users or the eligible users and their groups. Review exclusions, protect emergency access and select the intended grant or session controls.
3. Validate the scope and turn the policy **On** before requiring the context in PIM. If the role already requires the context, do not rely on the MFA fallback during a report-only rollout.
4. As a Privileged Role Administrator, go to **ID Governance** > **Privileged Identity Management** > **Microsoft Entra roles** > **Roles**. Select the role, open **Role settings** > **Edit** and select the context under **Activation**. Verify that an eligible user must satisfy the intended controls.

#### Related links

* [Configure authentication context for role activation in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-how-to-change-default-settings#on-activation-require-microsoft-entra-conditional-access-authentication-context)
* [Conditional Access authentication context](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-cloud-apps#authentication-context)

<!--- Results --->
%TestResult%
