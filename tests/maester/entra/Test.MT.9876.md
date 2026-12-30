Continuous access evaluation (CAE) is on by default. It lets supported services such as Exchange Online respond to critical events, including an account being disabled or a password reset, in near real time. Without CAE, a session can remain usable until the access token expires, typically about an hour.

A policy that turns off CAE can date back to the preview. Migrating the old settings could create a policy for **All users** and exclude the users and groups who already had CAE.

Maester checks enabled Conditional Access policies and policy plan rules. It flags **Disable** for **All users** even with exclusions. A narrower user assignment may be intentional. If the policy targets only some resources or has conditions, verify its effect. Microsoft requires **All resources** and no conditions for **Disable** to work. Strict location enforcement keeps CAE on. This check evaluates policy settings. It cannot verify how a specific client handles a session.

#### Remediation action

1. Ask the policy owner why CAE was turned off and whether anyone still needs the exception.
2. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Conditional Access** > **Policies**. Open the policy named in the report. For a plan rule, open the rule in its policy plan.
3. Review the assignments, exclusions, and other controls. Under **Session**, clear **Customize continuous access evaluation** to remove the override. If this is the only control, turn off the obsolete policy instead. Preserve any unrelated protections.
4. Test the change with a pilot group, verify sign-ins, and then roll it out to the remaining users.

#### Related links

- [Customize continuous access evaluation](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-session#customize-continuous-access-evaluation)
- [Continuous access evaluation and migration from the preview](https://learn.microsoft.com/entra/identity/conditional-access/concept-continuous-access-evaluation#enable-or-disable-cae)
- [Microsoft Graph session control for continuous access evaluation](https://learn.microsoft.com/graph/api/resources/continuousaccessevaluationsessioncontrol?view=graph-rest-beta)

<!--- Results --->
%TestResult%
