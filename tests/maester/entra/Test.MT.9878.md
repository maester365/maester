A Conditional Access policy can have a time condition that limits it to certain days, hours, or dates. A policy that requires multifactor authentication for everyone can be off at night or on weekends.

The Microsoft Entra admin center counts this condition but doesn't show it: a policy can say **1 condition selected** while every condition in the list says **Not configured**. Microsoft Graph v1.0 doesn't show it either: it can leave these policies out of the list. Maester reads the beta endpoint, which returns the condition.

Any account or app that can edit Conditional Access policies can add these hours with Microsoft Graph. An attacker can use them to open a gap that is hard to notice. Someone may also have set them on purpose. The check fails in both cases because administrators can't review the schedule in the admin center. Other checks can miss it. For example, MT.1007 can pass a policy that requires MFA only on weekdays.

Maester checks enabled policies and policy plan rules, including conditions shared by a plan. It shows dates with an explicit offset in UTC. Dates without an offset keep their original clock time. If Maester can't read a schedule or the policy plans, it returns Investigate unless it has already found a hidden schedule.

#### Remediation action

1. Find out who set the hours. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Monitoring & health** > **Audit logs** and set the **Service** filter to **Conditional Access**. Open the **Add Conditional Access policy** and **Update Conditional Access policy** events for the policy. The **Modified Properties** tab shows the condition as `times`, and the event shows who made the change. Microsoft Entra keeps these events for 30 days by default.
2. If nobody can explain the hours, treat the change as a possible compromise and review the account that made it.
3. If the hours are intentional, document them and explain why you need them. Otherwise, check who would be affected before removing them. Users might have to complete MFA or lose access outside the scheduled hours.
4. For a **policy plan rule**, follow the plan link in the report. Review the rule and the plan's shared conditions. The link ends with a plan ID. Don't use that ID in the command below.
5. For a **standalone policy** with an unintended schedule, use the policy ID at the end of the policy link in the report. Remove only the time condition with Microsoft Graph.

   ```powershell
   Connect-MgGraph -Scopes Policy.Read.All, Policy.ReadWrite.ConditionalAccess
   $uri = 'https://graph.microsoft.com/beta/identity/conditionalAccess/policies/<policy ID>'
   Invoke-MgGraphRequest -Method PATCH -Uri $uri -Body '{"conditions":{"times":null}}'
   (Invoke-MgGraphRequest -Method GET -Uri $uri).conditions.times
   ```

   The last command returns nothing once the condition is gone. Check that the other conditions still match the intended policy.

#### Related links

- [Use audit logs to troubleshoot Conditional Access policy changes](https://learn.microsoft.com/entra/identity/conditional-access/troubleshoot-policy-changes-audit-log)
- [Conditions in the Microsoft Entra sign-in logs, including time](https://learn.microsoft.com/graph/api/resources/appliedconditionalaccesspolicy?view=graph-rest-beta#properties)
- [Reversec: Backdooring Conditional Access policies](https://reversec.com/labs/posts/2026/04/its-just-a-matter-of-time-backdooring-conditional-access-policies)
- [Daniel Bradley: Configuring time-based Conditional Access policies](https://ourcloudnetwork.com/configuring-time-based-conditional-access-policies/)

<!--- Results --->
%TestResult%
