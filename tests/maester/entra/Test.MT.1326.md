A Conditional Access policy can have a time condition that limits it to certain days, hours, or dates. A policy that requires multifactor authentication for everyone can then be off at night or on weekends.

The Microsoft Entra admin center counts this condition but doesn't show it: a policy can say **1 condition selected** while every condition in the list says **Not configured**. Microsoft Graph v1.0 doesn't show it either: it leaves these policies out of the list. Maester reads the beta endpoint, which returns the condition.

Any account or app that can edit Conditional Access policies can add these hours with Microsoft Graph. An attacker can use them to open a gap that is hard to notice. Someone may also have set them on purpose. The check fails in both cases, because nobody can review these hours in the admin center and the other Conditional Access checks don't take them into account. For example, MT.1007 passes a policy that requires MFA only on weekdays.

#### Remediation action

1. Find out who set the hours. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Monitoring & health** > **Audit logs** and set the **Service** filter to **Conditional Access**. Open the **Add Conditional Access policy** and **Update Conditional Access policy** events for the policy. The **Modified Properties** tab shows the condition as `times`, and the event shows who made the change. Microsoft Entra keeps these events for 30 days by default.
2. If nobody can explain the hours, treat the change as a possible compromise and review the account that made it.
3. Check who signs in outside these hours. Once you remove them, the policy applies to these users at all times.
4. Remove the condition with Microsoft Graph. The rest of the policy stays as it is. The policy ID is at the end of the link in the report.

   ```powershell
   Connect-MgGraph -Scopes Policy.Read.All, Policy.ReadWrite.ConditionalAccess
   $uri = 'https://graph.microsoft.com/beta/identity/conditionalAccess/policies/<policy ID>'
   Invoke-MgGraphRequest -Method PATCH -Uri $uri -Body '{"conditions":{"times":null}}'
   (Invoke-MgGraphRequest -Method GET -Uri $uri).conditions.times
   ```

   The last command returns nothing once the condition is gone. For a rule in a policy plan, the link ends with the plan ID, so this command doesn't work. Create the plan again without the time condition.
5. If you need the hours, write down which policies have them and why, because the admin center won't tell the next administrator.

#### Related links

- [Use audit logs to troubleshoot Conditional Access policy changes](https://learn.microsoft.com/entra/identity/conditional-access/troubleshoot-policy-changes-audit-log)
- [Conditions in the Microsoft Entra sign-in logs, including time](https://learn.microsoft.com/graph/api/resources/appliedconditionalaccesspolicy?view=graph-rest-beta#properties)
- [Reversec: Backdooring Conditional Access policies](https://reversec.com/labs/posts/2026/04/its-just-a-matter-of-time-backdooring-conditional-access-policies)
- [Daniel Bradley: Configuring time-based Conditional Access policies](https://ourcloudnetwork.com/configuring-time-based-conditional-access-policies/)

<!--- Results --->
%TestResult%
