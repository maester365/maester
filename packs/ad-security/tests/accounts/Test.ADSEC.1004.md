Kerberos pre-authentication makes a client prove it knows the password before the domain controller replies. With "Do not require Kerberos preauthentication" (`DONT_REQ_PREAUTH`, 0x400000 of `userAccountControl`), anyone on the network can ask for an authentication reply for the account, without knowing its password. Part of that reply is encrypted with a key derived from the password, so it can be cracked offline ("AS-REP roasting"). Weak passwords fall quickly, and a privileged account is a direct path to the domain.

This check lists enabled accounts without pre-authentication, and marks those that are Tier 0.

#### Remediation action

1. Turn pre-authentication back on for each account listed:
   ```powershell
   Set-ADAccountControl -Identity <sAMAccountName> -DoesNotRequirePreAuth $false
   ```
2. If an old application needs it, find a replacement. Until then, give the account a unique, managed random password of at least 30 characters, keep it out of every privileged group (ASD, CISA and NSA guidance), and add it to the `ADSEC.Exclusions` setting for `ADSEC.1004` with the reason.
3. Reset the password of any account that had the flag, since its reply may already have been captured.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ANSSI Active Directory checklist: Kerberos pre-authentication disabled (vuln_kerberos_properties_preauth)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_kerberos_properties_preauth)
- [ANSSI Active Directory checklist: privileged accounts without Kerberos pre-authentication (vuln_kerberos_properties_preauth_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_kerberos_properties_preauth_priv)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: AS-REP Roasting (T1558.004)](https://attack.mitre.org/techniques/T1558/004/)
- [Microsoft Learn: UserAccountControl property flags](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/useraccountcontrol-manipulate-account-properties)
- [ASD Information Security Manual (ISM-1836, ISM-1795)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
