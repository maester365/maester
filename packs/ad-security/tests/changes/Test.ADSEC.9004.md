The permissions on AdminSDHolder are copied to every privileged account and group within the hour (see `ADSEC.4002`), so changing them is a known way for an attacker to keep control of a domain. Legitimate changes are rare: some product installations and schema upgrades make them.

This check reads the object's replication metadata and reports when its permissions changed within the change window, with the domain controller where the change was made.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Compare the current permissions with a known good copy or the defaults (`ADSEC.4002` lists entries for principals outside Tier 0).
2. Find who made the change (security event 5136 on the originating domain controller, if directory service changes are audited).
3. Remove unexpected entries; SDProp then corrects the privileged objects within an hour.

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)- [Microsoft Learn: ms-DS-Repl-Attribute-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replattributemetadata)

<!--- Results --->
%TestResult%
