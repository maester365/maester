An account synchronised from Active Directory to Microsoft Entra ID is controlled from Active Directory: its password (with password hash synchronisation), group memberships and attributes follow what is set on premises. A synchronised Tier 0 account therefore joins the two environments: whoever compromises it in Entra ID reaches the domain with its password, and whoever controls the domain can take over its cloud identity and whatever roles it holds there. ASD, CISA and NSA, and the ASD ISM (ISM-1952), ask for privileged accounts not to be synchronised, with separate accounts for Active Directory and Entra ID administration.

Microsoft Entra Connect writes its source anchor, `mS-DS-ConsistencyGuid`, on each account it synchronises (the default since 2017). This check lists enabled Tier 0 user accounts with that attribute set. It is an indicator, not proof: the attribute stays after an account is taken out of the sync scope, and older installations that anchor on `objectGUID`, or other sync tools, do not write it. Confirm each account in the Entra admin center (**On-premises sync enabled**) or in the Entra Connect scoping rules.

#### Remediation action

1. Exclude privileged accounts from synchronisation, for example by keeping them in an OU that Entra Connect does not synchronise, or with a scoping filter on a group or attribute.
2. Give administrators separate, cloud-only accounts for Entra ID roles.
3. After an account leaves the sync scope, confirm in Entra ID that its synchronised identity was deleted, and clear the anchor if the account will never be synchronised again:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -Clear 'mS-DS-ConsistencyGuid'
   ```

#### Related links

- [Microsoft Learn: Microsoft Entra Connect design concepts (using ms-DS-ConsistencyGuid as sourceAnchor)](https://learn.microsoft.com/entra/identity/hybrid/connect/plan-connect-design-concepts)
- [Microsoft Learn: Protecting Microsoft 365 from on-premises attacks](https://learn.microsoft.com/entra/architecture/protect-m365-from-on-premises-attacks)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1952)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Valid Accounts: Cloud Accounts (T1078.004)](https://attack.mitre.org/techniques/T1078/004/)

<!--- Results --->
%TestResult%
