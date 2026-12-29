Domain controllers, like other domain members, change their computer account password every 30 days by default. The password of a domain controller account is extremely valuable: with it, an attacker can impersonate the DC, for example to replicate every secret in the domain. A password that no longer changes means a stolen copy keeps working, and usually points to a DC that is offline or where password changes have been turned off.

This check lists domain controller accounts whose password is older than 45 days, the limit ANSSI uses (grade 1). ASD, CISA and NSA recommend that computer account passwords change every 30 days, the Windows default.

#### Remediation action

1. Check that the domain controller is online and replicating (`repadmin /showrepl`).
2. Make sure "Domain member: Disable machine account password changes" is not enabled for domain controllers.
3. Reset the password from the domain controller if needed:
   ```powershell
   Reset-ComputerMachinePassword -Server <another dc>
   ```

#### Related links

- [Microsoft Learn: Domain member: Disable machine account password changes](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/domain-member-disable-machine-account-password-changes)
- [ANSSI Active Directory checklist: domain controllers with an unchanged computer account password (vuln_password_change_dc_no_change)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_dc_no_change)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)

<!--- Results --->
%TestResult%
