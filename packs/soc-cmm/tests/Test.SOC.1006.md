Verifies that Microsoft Sentinel is connected to GitHub or Azure DevOps via **Repositories** for detection-as-code lifecycle management and that recent deployments succeeded.

Managing analytics rules, hunting queries, automation rules, and workbooks in version control provides peer review, change auditing, and rollback capability required for SOC-CMM Process (Detection Engineering) maturity Level 4.

#### Remediation action

1. Open **Microsoft Sentinel** and navigate to **Content management** > **Repositories**.
2. Click **Add new** and connect your GitHub or Azure DevOps repository holding Sentinel ARM/Bicep or YAML content.
3. Configure pull-request review and automated deployment pipelines for analytics rules and playbooks.

#### Related links

* [Deploy custom content from your repository in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/ci-cd)

<!--- Results --->
%TestResult%
