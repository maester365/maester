Members of the Protected Users group get stronger sign-in protections, enforced by the domain controllers and by Windows: no NTLM, no DES or RC4 in Kerberos pre-authentication, no delegation, no cached credentials, and ticket-granting tickets that last four hours. That greatly limits what an attacker can do with an administrator's stolen credentials.

This check lists enabled Tier 0 user accounts that are not members of Protected Users, directly or through nesting. It leaves out the built-in Administrator, which is often the break-glass account, krbtgt, and accounts with a service principal name, which Protected Users would stop from running services (`ADSEC.2013` lists those). If the group does not exist, the check fails and says why. ASD, CISA and NSA, and the ASD ISM (ISM-1620), ask for every privileged user account to be in Protected Users; ANSSI rates privileged accounts outside it as grade 3. `ADSEC.2008` lists Tier 0 accounts that are not protected from delegation.

#### Remediation action

1. Add administrators' personal accounts to Protected Users, a few at a time, after testing that the tools they use still work (for example, nothing that needs NTLM):
   ```powershell
   Add-ADGroupMember -Identity 'Protected Users' -Members <sAMAccountName>
   ```
2. Do not add service accounts, computer accounts or the break-glass account you use when Kerberos is unavailable. Add any such account to `ADSEC.Exclusions` for `ADSEC.2012` with the reason.

#### Related links

- [Microsoft Learn: Protected Users security group](https://learn.microsoft.com/windows-server/security/credentials-protection-and-management/protected-users-security-group)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1620)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: privileged accounts outside Protected Users (vuln_protected_users)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_protected_users)

<!--- Results --->
%TestResult%
