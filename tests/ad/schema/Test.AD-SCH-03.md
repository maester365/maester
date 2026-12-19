Reports the forest schema's `objectVersion` and lists every visible `classSchema` definition, including custom classes. This combines the version and details formerly reported by **AD-SCH-03** and **AD-SCH-04**.

The schema defines which object types and attributes Active Directory can store and the constraints that apply to them. This inventory helps you:

- Verify application prerequisites and plan upgrades.
- Compare standard and custom classes with the approved schema baseline.
- Investigate unexpected or missing definitions.

#### Control type

**Operational** — inventory for compatibility, upgrade planning, and change review.

#### How the test works

This check requires an Active Directory connection over LDAPS or StartTLS.

The report includes:

- **Version:** `objectVersion` and its Windows Server release when known. **91** corresponds to Windows Server 2025; **89** and **90** are intermediate revisions introduced with that release. An unmapped value is reported as observed, not judged unsupported.
- **Container:** schema naming context and, when available, creation date, last modification date, and GUID. The container's modification date does not track edits to individual definitions.
- **Class inventory:** name, LDAP display name, and distinguished name of every visible class definition, with no top-N limit. Attribute definitions are counted separately. The total can also include objects that are neither class nor attribute definitions.

The result is **Investigate**. Schema revision is not a functional level or the OS version of each domain controller. The inventory reflects only what the querying account can see on the selected controller.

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
