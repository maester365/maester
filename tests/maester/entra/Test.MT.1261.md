Medium-risk users should not be left unremediated in Entra ID Protection.

Entra ID Protection rates a user's risk and tracks a risk state for each flagged user. A medium-risk flag only clears when the risk is remediated, for example by a password reset, or when an admin dismisses it or confirms the user safe. Until then the signals that triggered the flag have not been addressed. Dismissing a flag clears it but does not change the user's password, so investigate first.

This check reports users whose risk level is **medium** and whose risk state is still active and unremediated (`atRisk` or `confirmedCompromised`). States that represent a handled flag (`remediated`, `dismissed`, `confirmedSafe`, `none`) are not reported. Deleted users are not reported either: they can stay in the risk report, but a deleted account cannot sign in and leaves nothing to remediate. The check reads risk only and never changes a user's risk state.

If a reported user holds a privileged directory role, active or PIM-eligible, directly or as a member of a role-assignable group, the result lists the role and shows that entry first, since even a medium-risk flag on an admin account warrants prompt investigation. The same goes for **indirectly privileged users**, who hold no privileged role but can obtain one: owners of a privileged application or of a role-assignable group that holds a privileged role, holders of a role limited to a privileged application, and eligible members of such a group in PIM for Groups. Their entry says how they are privileged. Set `IncludeIndirectlyPrivilegedUsers` to `false` in the Maester configuration to call out role holders only. [MT.1328](https://maester.dev/docs/tests/MT.1328) lists every indirectly privileged user.

The check needs the Microsoft Graph permission `IdentityRiskyUser.Read.All`, which Maester does not request by default. Without it the check is skipped. To identify privileged users, it also reads directory roles, which needs `RoleManagement.Read.Directory` or `RoleManagement.Read.All`, and the members of role-assignable groups, which needs `GroupMember.Read.All` or `Directory.Read.All`. If those reads fail, the users are still reported with a note. Connect with `Connect-Maester -IncludePreview`, or grant the permission to the app registration that runs Maester.

A companion check, MT.1260, reports on high-risk users. This check is about the outcome (users actually left unremediated). It is complementary to MT.1253, which checks that a Conditional Access policy requiring risk remediation is in place; one checks the control, this one checks the result.

#### Remediation action

1. Open the [Microsoft Entra admin center](https://entra.microsoft.com) and navigate to **Protection** > **Identity Protection** > **Risky users**.
2. Locate each reported user by their user principal name. Start with any user listed with a privileged role.
3. Investigate the risk detections behind the flag and decide whether the account is compromised.
4. Remediate the risk by the appropriate path:
   - If compromised, require a password reset, revoke the user's refresh tokens, and review recent sign-ins and activity.
   - If the activity is confirmed safe after investigation, dismiss the user's risk or confirm the user safe so the flag clears.
5. Consider a risk-based Conditional Access policy so that future medium-risk users are remediated automatically rather than left waiting for manual review.

#### Related links

* [Remediate risks and unblock users](https://learn.microsoft.com/entra/id-protection/howto-identity-protection-remediate-unblock)
* [Investigate risk with Microsoft Entra ID Protection](https://learn.microsoft.com/entra/id-protection/howto-identity-protection-investigate-risk)
* [What is risk in Microsoft Entra ID Protection](https://learn.microsoft.com/entra/id-protection/concept-identity-protection-risks)

<!--- Results --->
%TestResult%
