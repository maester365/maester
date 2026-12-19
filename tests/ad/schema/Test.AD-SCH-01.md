Inventories the visible Active Directory schema objects by creation year. This check combines the counts and details formerly reported by **AD-SCH-01** and **AD-SCH-02**.

Operating system upgrades, application deployments such as Exchange, and custom extensions can add schema objects. A year with an unusual number of new objects is a useful place to start looking when troubleshooting a rollout or reviewing whether changes were approved. A spike alone does not establish that anything was unauthorized.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The check groups visible schema objects by the year in `whenCreated`. It reports the total number of visible objects, the number of creation years, a count for each year, and the names and distinguished names of objects with a usable creation date. Objects without a usable date count toward the total but are excluded from the year tables.

The result is **Investigate**, not pass or fail. `whenCreated` dates object creation only; it does not show later edits, who made a change, or whether it was approved. Use change records and directory audit logs to answer those questions.

#### Remediation action

1. Compare unexplained clusters of new objects with approved schema extensions, upgrade records, and application rollout dates.
2. If the inventory is unavailable or unexpectedly sparse, verify schema read access on the queried domain controller before drawing conclusions.
3. Document and test planned schema extensions through change control. Review Schema Admins membership and use directory change auditing to monitor edits that this inventory cannot show.

#### Related tests

- [AD-SCH-03](https://maester.dev/docs/tests/AD-SCH-03) reports the schema version and lists the visible class definitions.

<!--- Results --->
%TestResult%
