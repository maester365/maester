Verifies that every Microsoft Sentinel workspace is connected to GitHub or Azure DevOps via **Repositories** (detection-as-code) and that each repository's latest deployment succeeded (`deploymentState` / `deploymentResult`).

Managing analytics rules, hunting queries, automation rules, and workbooks in version control enforces peer review, change auditing, and repeatable rollbacks.

#### Remediation action

1. Open **[Microsoft Sentinel](https://portal.azure.com/#blade/HubsExtension/BrowseResourceBlade/resourceType/microsoft.securityinsightsarg%2Fsentinel)** and select each non-compliant workspace.
2. Navigate to **Content management** > **Repositories**.
3. Connect a GitHub or Azure DevOps repository holding your Sentinel detection and automation content, or inspect failed deployment logs for any unhealthy connection and fix the template or permissions error.

#### Related links

* [Deploy custom content from your repository in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/ci-cd)

<!--- Results --->
%TestResult%
