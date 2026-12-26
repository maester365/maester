A computer account in a group such as Domain Admins or Administrators makes every local administrator, and any service running as SYSTEM on that computer, a domain administrator. That computer becomes Tier 0, but is rarely protected like one. It is sometimes done as a shortcut for an application, such as a management or backup server.

This check lists computer accounts that are direct or nested members of Tier 0 groups, other than domain controllers in the domain controller groups. It also lists the Domain Computers group when it is nested in a Tier 0 group, which makes every computer in the domain privileged. ASD, CISA and NSA recommend that neither computers nor Domain Computers are members of privileged groups.

#### Remediation action

1. Find which rights the application on the computer actually needs, and grant only those (for example, delegated permissions on specific OUs).
2. Remove the computer from the group:
   ```powershell
   Remove-ADGroupMember -Identity '<group>' -Members '<computer>$'
   ```
3. If it must stay, manage the computer as Tier 0: limit who administers it, and harden it like a domain controller.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: Enterprise access model](https://learn.microsoft.com/security/privileged-access-workstations/privileged-access-access-model)
- [ASD Information Security Manual (ISM-1940)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
