Agent Identities, Blueprint Principals, and Blueprints should have assigned sponsors.

Sponsors provide business ownership and ongoing accountability for AI agents. While technical owners maintain configuration and authentication settings, sponsors justify why the agent exists, approve access scopes, and ensure the agent's activities remain aligned with organizational security policies.

Microsoft Entra requires a sponsor when an Agent Identity or a Blueprint is created. But a sponsorship doesn't outlive the sponsor's account: when the account is deleted, the agent can be left with no sponsor at all. A sponsor on the Blueprint doesn't make up for it, because each object has its own sponsors.

This check audits all Agent Identities, Blueprint Principals, and Blueprints to verify that each one has at least one sponsor, and that its sponsors aren't all disabled accounts. When the tenant has none of these objects, the check is skipped as not applicable.

If Microsoft Graph doesn't return the account status of an object's only sponsor, the result is **Investigate**. Check that the account is enabled, or let Maester read users.

### Remediation action:

1. Open the [Microsoft Entra admin center][entra-admin-center] and navigate to **Entra ID** > **Agents** > **Agent identities**, or **Agent blueprints** for a Blueprint or Blueprint Principal.
2. Search for the reported object by its **Object ID** or display name.
3. Under **Access**, select **Owners and sponsors**.
4. For a Blueprint or Blueprint Principal, select the **Agent blueprint** or **Agent blueprint principal** tab.
5. Select **Add** > **Add sponsor**, choose the appropriate business manager or
   department lead, and select **Add**.
6. Verify that the active sponsors are listed.

To keep a sponsor when someone leaves, add a group next to the person. A Microsoft 365 group or a group with dynamic membership can be a sponsor. See [which groups are supported][sponsor-types].

### Related links

* [View and manage agent blueprints][manage-blueprints]
* [Manage sponsors for Entra Agent ID][manage-sponsors]

[entra-admin-center]: https://entra.microsoft.com
[manage-blueprints]: https://learn.microsoft.com/entra/agent-id/identity-platform/manage-agent-blueprint
[manage-sponsors]: https://learn.microsoft.com/entra/agent-id/manage-owners-sponsors-agents
[sponsor-types]: https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers#sponsors

<!--- Results --->
%TestResult%
