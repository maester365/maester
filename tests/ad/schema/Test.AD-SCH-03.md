Reports the forest schema's `objectVersion` and lists every visible `classSchema` definition, including custom classes. This combines the version and details formerly reported by **AD-SCH-03** and **AD-SCH-04**. Attribute definitions are counted separately; there is no top-N limit on the class list.

The result is **Investigate**. Version 91 is a Windows Server 2025 schema revision, not a domain or forest functional level or proof of the OS running on every controller. The inventory reflects what the querying account can see on the selected controller.

#### Remediation action

Compare the version and definitions with your forest's approved schema baseline. If classes are missing, confirm read access and schema replication before interpreting the inventory. Do not upgrade solely on the basis of this result.

#### Related links

- [Schema updates in Windows Server](https://learn.microsoft.com/en-us/windows-server/identity/ad-ds/deploy/schema-updates)

<!--- Results --->
%TestResult%
