Reports the forest schema's `objectVersion` and lists every visible `classSchema` definition, including custom classes. This combines the version and details formerly reported by **AD-SCH-03** and **AD-SCH-04**.

The schema defines the types of objects Active Directory can store, the attributes those objects can have, and the constraints that apply to them. Knowing the schema revision and which classes are present helps verify application prerequisites, plan upgrades, and investigate differences from an approved schema baseline.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The report maps the observed `objectVersion` to a known Windows Server release where possible. Version **91** is a Windows Server 2025 schema revision; versions **89** and **90** are intermediate revisions introduced with the same release. An unmapped value is reported as observed, not judged unsupported. Schema version is distinct from domain or forest functional level and does not identify the OS running on each domain controller.

The report includes the schema naming context and, when available, the container's creation date, last modification date, and GUID. The container's modification date is not a history of edits to individual definitions. The class list has no top-N limit; it shows each visible class's name, LDAP display name, and distinguished name. Attribute definitions are counted separately, and the total schema object count can also include objects that are neither class nor attribute definitions.

The result is **Investigate**. The inventory reflects what the querying account can see on the selected controller, not what every controller has replicated.

#### Remediation action

1. Compare the version and class definitions with documented schema extensions and application requirements. Investigate unexpected classes through change records and audit logs before drawing conclusions.
2. If expected definitions are missing, confirm schema read access and replication on the selected controller. Do not upgrade solely on the basis of this result.
3. Keep Schema Admins membership limited and monitored, and approve, test, and document schema extensions before rollout.

#### Related tests

- [AD-SCH-01](https://maester.dev/docs/tests/AD-SCH-01) groups schema objects by creation year.
- [AD-DOM-01](https://maester.dev/docs/tests/AD-DOM-01) and [AD-FOR-01](https://maester.dev/docs/tests/AD-FOR-01) report domain and forest functional levels, respectively.

#### Related links

- [Schema updates in Windows Server](https://learn.microsoft.com/en-us/windows-server/identity/ad-ds/deploy/schema-updates)

<!--- Results --->
%TestResult%
