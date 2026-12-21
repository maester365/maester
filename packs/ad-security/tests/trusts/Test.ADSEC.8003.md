SID filtering on a forest trust stops the trusted forest from adding arbitrary SIDs, for example from `sIDHistory`, to its users' tickets. Enabling SID history on a forest trust (`netdom trust /EnableSIDHistory:Yes`, which sets `TREAT_AS_EXTERNAL`, 0x40 of `trustAttributes`) relaxes that filtering to the level of an external trust: SIDs from this forest are then accepted, except for a few well-known ones. Anyone who controls the other forest can then give their accounts the SID of a privileged group of this forest (other than the built-in ones).

This check lists forest trusts where this domain trusts the other forest (outbound or two-way) and SID history is enabled. It is usually turned on for a migration and then forgotten.

#### Remediation action

1. Confirm that no migration still needs it.
2. Turn SID history off for the trust:
   ```powershell
   netdom trust <this domain> /domain:<other forest> /EnableSIDHistory:No
   ```

#### Related links

- [Microsoft Learn: Trust-Attributes attribute](https://learn.microsoft.com/windows/win32/adschema/a-trustattributes)
- [MITRE ATT&CK: Access Token Manipulation: SID-History Injection (T1134.005)](https://attack.mitre.org/techniques/T1134/005/)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ANSSI Active Directory checklist: outbound forest trusts with SID history enabled (vuln_trusts_forest_sidhistory)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_trusts_forest_sidhistory)

<!--- Results --->
%TestResult%
