Inventories the visible Active Directory schema objects by creation year. This check combines the counts and details formerly reported by **AD-SCH-01** and **AD-SCH-02**.

The result is **Investigate**, not pass or fail. Creation dates help correlate schema extensions with rollout or change records, but do not show later edits. Objects without a readable creation date are counted separately.

#### Remediation action

Compare the inventory with approved schema changes. If the inventory is unavailable or unexpectedly sparse, verify schema read access and the queried domain controller before drawing conclusions.

<!--- Results --->
%TestResult%
