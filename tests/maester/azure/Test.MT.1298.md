Verifies that every Microsoft Sentinel workspace has at least one enabled automation rule to support automated incident triage, enrichment, or SOAR playbook execution.

Automation rules reduce Tier-1 alert fatigue, standardize incident assignment and tagging, and lower Mean Time to Acknowledge (MTTA) and Mean Time to Respond (MTTR).

#### Remediation action

1. Open **[Microsoft Sentinel](https://portal.azure.com/#blade/HubsExtension/BrowseResourceBlade/resourceType/microsoft.securityinsightsarg%2Fsentinel)** and select each non-compliant workspace.
2. Navigate to **Configuration** > **Automation**.
3. Create and enable **Automation rules** to assign owners, tag incidents, suppress known benign patterns, and invoke **Playbooks** (Logic Apps) for High-severity alerts.

#### Related links

* [Automate threat response in Microsoft Sentinel with automation rules](https://learn.microsoft.com/azure/sentinel/automate-incident-handling-with-automation-rules)
* [Automate threat response with playbooks in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/automate-responses-with-playbooks)

<!--- Results --->
%TestResult%
