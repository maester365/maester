Inventories the visible Active Directory schema objects by creation year. This check combines the counts and details formerly reported by **AD-SCH-01** and **AD-SCH-02**.

Common reasons for new schema objects include:

- **Windows Server upgrades** that introduce new definitions.
- **Application deployments**, such as Exchange, that extend the schema.
- **Custom extensions** that add classes or attributes.

A spike can help narrow a troubleshooting or change-control review, but is not evidence of unauthorized activity on its own.

#### Control type

**Operational** — inventory for change review and troubleshooting.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The check groups visible schema objects by the year in `whenCreated` and reports:

- **Summary:** total visible objects, number of creation years, and objects without a usable date.
- **Year counts:** how many objects were created in each year.
- **Object details:** the name and distinguished name of each dated object. Undated objects still count toward the total.

The result is **Investigate**, not pass or fail. Creation dates do not show later edits, who made them, or whether they were approved. Use change records and directory audit logs for that.

#### Remediation action

1. Compare unexplained clusters of new objects with approved schema extensions, upgrade records, and application rollout dates.
2. If the inventory is unavailable or unexpectedly sparse, verify schema read access on the queried domain controller before drawing conclusions.
3. Document and test planned schema extensions through change control. Review Schema Admins membership and use directory change auditing to monitor edits that this inventory cannot show.

#### Related tests

- [AD-SCH-03](https://maester.dev/docs/tests/AD-SCH-03) reports the schema version and lists the visible class definitions.

<!--- Results --->
%TestResult%
