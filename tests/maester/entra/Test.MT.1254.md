Tenant Configuration Management monitors should report no active configuration drift.

Monitors in Microsoft Entra Tenant Governance compare your settings in Entra, Exchange Online, Intune, Teams, Purview and Defender with an approved baseline. An active drift means the tenant is no longer in that state: an emergency change that was never written back, a change made outside your change process, or an attacker who weakened a policy to keep access.

This check has one result per monitor, `MT.1254.<monitor id>`. It fails when the monitor reports an active drift, and lists each drifted property with its current and desired value. When a monitor reports no drift but is inactive, overdue, has not run yet or its last run did not succeed, the result is **Investigate**, because the settings may not have been checked. Without monitors the check is skipped. To leave out a monitor, disable `MT.1254.<monitor id>` in `TestSettings` or run with `-ExcludeTestId`.

The result shows configuration values without redaction. Treat the report as confidential.

#### Remediation action

1. In the results below, select a monitor to open it in the [Microsoft Entra admin center](https://entra.microsoft.com), or browse to **Tenant Governance** > **Monitors**.
2. Select the **Configuration drifts** tab and open each drift listed in the results.
3. Select the **Drifted properties** value to compare the actual and the expected value, and find out who changed the setting in the audit log of the workload.
4. If the change was not approved, restore the setting to the desired value. If it was approved, update the monitor's baseline to the new value.
5. Wait for the next monitor run (monitors run every six hours by default). It marks the drift as `fixed`.
6. If a monitor is inactive, or its last run failed, check its **Monitor results** and grant the Tenant Configuration Management service principal the permissions it needs.

#### Related links

* [Configuration management in Microsoft Entra Tenant Governance](https://learn.microsoft.com/entra/id-governance/tenant-governance/configuration-management)
* [View monitor results and manage monitors](https://learn.microsoft.com/entra/id-governance/tenant-governance/how-to-see-monitor-results)
* [Set up permissions for tenant monitoring](https://learn.microsoft.com/entra/id-governance/tenant-governance/how-to-set-up-permissions-tenant-monitoring)
* [Microsoft Graph - List configurationDrifts](https://learn.microsoft.com/graph/api/configurationmanagement-list-configurationdrifts?view=graph-rest-1.0)

<!--- Results --->
%TestResult%
