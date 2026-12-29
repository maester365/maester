When group A is a member of group B and B, directly or through other groups, is a member of A, every member of any group in the loop is a member of all of them. Active Directory allows this, but it makes membership hard to reason about: an account added to one group quietly gains every right of the others, reviews of who is in a privileged group become unreliable, and tools and scripts that expand membership can stop, loop or give wrong answers. ANSSI rates loops as a hygiene issue to clean up.

This check reads every group of the domain that is a member of another group, follows the `memberOf` links between them, and lists each set of groups that forms a loop. It follows links within this domain only: a loop through a group in another domain is not seen.

#### Remediation action

1. For each loop, decide which nesting was intended and remove the membership that closes the loop:
   ```powershell
   Remove-ADGroupMember -Identity <outer group> -Members <inner group>
   ```
2. Check that no account lost or gained access it needs, and record the intended nesting so the loop is not recreated.

#### Related links

- [ANSSI Active Directory checklist: loops in group memberships (vuln_group_loop)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_group_loop)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
