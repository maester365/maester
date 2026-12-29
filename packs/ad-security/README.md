# Active Directory Security pack

Security checks for on-premises Active Directory: accounts and passwords, Kerberos and delegation, privileged
access, permissions and ownership, Active Directory Certificate Services (AD CS), Group Policy, domain controller
and protocol hardening, trusts, change detection and hybrid identity. 189 checks, each with what it found, why it
matters and how to fix it.

The pack ships with Maester and is on by default. It is in **preview**: checks and their results may still change.
Its ID is `maester.ad-security`, its code `ADSEC`, and its tests are `ADSEC.<n>`. It needs no `Install-MtPack`.

Full guide, including how the pack differs from Maester's built-in Active Directory tests:
[maester.dev/docs/packs/ad-security](https://maester.dev/docs/packs/ad-security).

## Quick start

```powershell
Connect-Maester -Service ActiveDirectory
Invoke-Maester                             # Maester's tests, the built-in AD tests and this pack
Invoke-Maester -Pack ADSEC -SkipBuiltIn    # this pack only
```

The pack has no connection of its own. It reads the directory over Maester's Active Directory connection, with
the same domain controller, TLS mode and credential, so you connect once:

```powershell
Connect-Maester -Service ActiveDirectory -ActiveDirectoryCredential (Get-Credential)
```

The checks run on Windows only, and only once Active Directory is connected; otherwise they are not run.

The credential reaches LDAP only. SYSVOL and the servers (domain controllers, certification authorities and DNS
servers) are read as the Windows user running Maester. To read them as another account, start PowerShell with
`runas /netonly /user:DOMAIN\account pwsh`. The server checks need local administrator rights on each server; a
server that refuses is skipped quickly and the check reports it.

To turn the pack off, add `{ "Id": "maester.ad-security", "Enabled": false }` to `Packs` in `maester-config.json`.

## How the checks were written

Every check was written from scratch for Maester. No code or text was taken from other products. What each check
looks for, and the values it accepts, come from published reference documents:

- Microsoft's documentation of Active Directory, AD CS, Group Policy and Windows security, and its security advisories
- NIST SP 800-63B-4, *Digital Identity Guidelines: Authentication and Authenticator Management*
- ASD, CISA and NSA, *Detecting and mitigating Active Directory compromises*
- The ASD Information Security Manual (ISM)
- ANSSI, *Active Directory security checklist*
- The CIS Microsoft Windows Server 2025 Benchmark (Domain Controller profile), cited by recommendation number only
- MITRE ATT&CK (v20.1), for the techniques each check addresses
- Published research on AD CS, *Certified Pre-Owned*, for the ESC names of certificate attack paths

Where these sources set a value, such as a password age or an inactivity limit, the default follows them and the
setting's description says which one. Each check's page links to the guidance it follows.

## Checks

| ID | Title | Severity | Needs |
| --- | --- | --- | --- |
| ADSEC.1001 | Enabled user accounts should not be allowed an empty password | High | LDAP |
| ADSEC.1002 | Accounts should not store passwords with reversible encryption | High | LDAP |
| ADSEC.1003 | Accounts should not use DES encryption for Kerberos | Medium | LDAP |
| ADSEC.1004 | User accounts should require Kerberos pre-authentication | High | LDAP |
| ADSEC.1005 | User account passwords should expire | Medium | LDAP |
| ADSEC.1006 | User account passwords should have been changed recently | Low | LDAP |
| ADSEC.1007 | Accounts should not have a password stored in a readable attribute | Medium | LDAP |
| ADSEC.1008 | The built-in Guest account should be disabled | Medium | LDAP |
| ADSEC.1009 | Accounts should have their default primary group | Medium | LDAP |
| ADSEC.1010 | Computer accounts should change their password regularly | Medium | LDAP |
| ADSEC.1011 | Computer accounts should not be left without a password | Medium | LDAP |
| ADSEC.1012 | Computers should run a supported version of Windows | Low | LDAP |
| ADSEC.1013 | Smart card accounts should have their hidden password rotated | Low | LDAP |
| ADSEC.1014 | The built-in Administrator password should be changed regularly | High | LDAP |
| ADSEC.1015 | The built-in Administrator account should not be used day to day | Medium | LDAP |
| ADSEC.1016 | Group managed service accounts should rotate their password | Medium | LDAP |
| ADSEC.1017 | Group managed service accounts should be in use | Low | LDAP |
| ADSEC.1018 | Fine-grained password policies should apply to users or global security groups | Medium | LDAP |
| ADSEC.1019 | Services should run as group managed service accounts | Medium | LDAP |
| ADSEC.1020 | User accounts that are not used should be disabled | Medium | LDAP |
| ADSEC.1021 | Accounts should not keep SID history | Medium | LDAP |
| ADSEC.1022 | Computer accounts should have a DNS host name that matches their account name | Medium | LDAP |
| ADSEC.1023 | Tier 0 user accounts should not have an email address | Low | LDAP |
| ADSEC.1024 | Fine-grained password policies should not be weaker than the domain policy or current guidance | Medium | LDAP |
| ADSEC.2001 | Accounts with constrained delegation should be reviewed | Info | LDAP |
| ADSEC.2002 | Accounts should not use constrained delegation with any authentication protocol | Medium | LDAP |
| ADSEC.2003 | No account should be allowed to delegate to domain controller services | Critical | LDAP |
| ADSEC.2004 | No account should be allowed to delegate to the krbtgt service | Critical | LDAP |
| ADSEC.2005 | Constrained delegation should not target services that no longer exist | Medium | LDAP |
| ADSEC.2006 | The krbtgt account should not allow resource-based constrained delegation | Critical | LDAP |
| ADSEC.2007 | Domain controllers should not allow resource-based constrained delegation | High | LDAP |
| ADSEC.2008 | Privileged accounts should not be delegable | High | LDAP |
| ADSEC.2009 | User accounts with service principal names should support AES | Medium | LDAP |
| ADSEC.2010 | Domain controllers should not allow DES or RC4 for Kerberos | Medium | LDAP |
| ADSEC.2011 | Accounts should not use weak explicit certificate mappings | Medium | LDAP |
| ADSEC.2012 | Privileged user accounts should be members of Protected Users | Medium | LDAP |
| ADSEC.2013 | User accounts with service principal names should be reviewed | Info | LDAP |
| ADSEC.2014 | No service principal name should be held by more than one account | Medium | LDAP |
| ADSEC.3001 | Privileged account passwords should expire | High | LDAP |
| ADSEC.3002 | Privileged account passwords should have been changed recently | High | LDAP |
| ADSEC.3003 | Privileged accounts should be removed or disabled when not used | Medium | LDAP |
| ADSEC.3004 | Disabled accounts should be removed from privileged groups | Low | LDAP |
| ADSEC.3005 | Accounts that are no longer privileged should not keep adminCount | Low | LDAP |
| ADSEC.3006 | Members of protected groups should be protected by AdminSDHolder | Medium | LDAP |
| ADSEC.3007 | Operator groups should be empty | Medium | LDAP |
| ADSEC.3008 | Schema Admins should be empty | Medium | LDAP |
| ADSEC.3009 | Computer accounts should not be members of privileged groups | Medium | LDAP |
| ADSEC.3010 | Principals from other forests should not be members of privileged groups | Medium | LDAP |
| ADSEC.3011 | The number of privileged accounts should be kept small | Low | LDAP |
| ADSEC.3012 | DnsAdmins should have no members outside Tier 0 | Medium | LDAP |
| ADSEC.3013 | Pre-Windows 2000 Compatible Access should not include Everyone or Anonymous | Medium | LDAP |
| ADSEC.3014 | Distributed COM Users and Performance Log Users should be empty | Low | LDAP |
| ADSEC.3015 | Cert Publishers should contain only certification authority computers | Low | LDAP |
| ADSEC.3016 | Privileged account passwords should not be cached on read-only domain controllers | High | LDAP |
| ADSEC.3017 | Read-only domain controller password replication policies should exclude privileged and broad groups | Medium | LDAP |
| ADSEC.3018 | Privileged accounts should not use roaming profiles | Low | LDAP |
| ADSEC.3019 | Privileged accounts should be subject to a strong password policy | High | LDAP |
| ADSEC.3020 | Exchange permission groups should contain only Exchange servers and Tier 0 administrators | High | LDAP |
| ADSEC.3021 | Group Policy Creator Owners and groups chosen for review should contain only Tier 0 principals | Medium | LDAP |
| ADSEC.3022 | Pre-Windows 2000 Compatible Access should contain only Authenticated Users | Low | LDAP |
| ADSEC.3023 | Read-only domain controller groups and accounts should keep their safe defaults | Medium | LDAP |
| ADSEC.3024 | Groups should not be nested in a loop | Low | LDAP |
| ADSEC.3025 | Privileged user accounts should not have a service principal name | Critical | LDAP |
| ADSEC.3026 | Privileged user accounts should require a smart card for interactive sign-in | Medium | LDAP |
| ADSEC.4001 | Only domain controllers and administrators should hold directory replication rights | Critical | LDAP (permissions) |
| ADSEC.4002 | Only Tier 0 principals should control the AdminSDHolder object | Critical | LDAP (permissions) |
| ADSEC.4003 | AdminSDHolder should not inherit permissions | Critical | LDAP (permissions) |
| ADSEC.4004 | Only Tier 0 principals should control the domain object | High | LDAP (permissions) |
| ADSEC.4005 | Key Admins and Enterprise Key Admins should not have full control of the domain | Medium | LDAP (permissions) |
| ADSEC.4006 | Privileged objects should be owned by Tier 0 principals | Medium | LDAP (permissions) |
| ADSEC.4007 | Only Tier 0 principals should control privileged objects | High | LDAP (permissions) |
| ADSEC.4008 | Privileged user accounts should not have unexpected key credentials | Medium | LDAP |
| ADSEC.4009 | Delegated permissions on the domain and its OUs should not allow account takeover | Medium | LDAP (permissions) |
| ADSEC.4010 | Only Tier 0 principals should be able to change the schema | High | LDAP (permissions) |
| ADSEC.4011 | Only intended principals should be able to read LAPS passwords | High | LDAP (permissions) |
| ADSEC.4012 | Only Tier 0 principals should be able to restore deleted objects | Medium | LDAP (permissions) |
| ADSEC.4013 | Principals outside Tier 0 should not be able to create delegated managed service accounts | High | LDAP (permissions) |
| ADSEC.4014 | Accounts should not hide their primary group | High | LDAP |
| ADSEC.4015 | Only Tier 0 principals should be able to add domain controllers | High | LDAP |
| ADSEC.4016 | Only Tier 0 principals should have access to the DPAPI backup keys | High | LDAP |
| ADSEC.4017 | Only Tier 0 principals and DnsAdmins should control the MicrosoftDNS containers | High | LDAP (permissions) |
| ADSEC.4018 | Organizational units should be protected from accidental deletion | Low | LDAP (permissions) |
| ADSEC.4019 | Only intended principals should be able to read BitLocker recovery keys | High | LDAP (permissions) |
| ADSEC.4020 | Only Tier 0 principals should control subnets, site links and the site containers | Medium | LDAP (permissions) |
| ADSEC.4021 | Permissions should not name accounts that no longer exist | Low | LDAP (permissions) |
| ADSEC.4022 | Domain Computers should not have write permissions on directory objects | High | LDAP (permissions) |
| ADSEC.4023 | Only Tier 0 principals should control the DnsAdmins group | High | LDAP (permissions) |
| ADSEC.4024 | Only Tier 0 principals should control KDS root keys or who may read gMSA passwords | High | LDAP (permissions) |
| ADSEC.4025 | Only Tier 0 principals should be able to link GPOs to OUs that hold privileged objects | High | LDAP (permissions) |
| ADSEC.4026 | Only Tier 0 principals should control the SYSVOL replication settings | High | LDAP (permissions) |
| ADSEC.5001 | Certificate templates should not let ordinary users request authentication certificates for anyone (ESC1) | Critical | LDAP (permissions) |
| ADSEC.5002 | Ordinary users should not be able to obtain any-purpose certificates (ESC2) | High | LDAP (permissions) |
| ADSEC.5003 | Ordinary users should not be able to obtain enrollment agent certificates (ESC3) | High | LDAP (permissions) |
| ADSEC.5004 | Only Tier 0 principals should be able to change published certificate templates (ESC4) | High | LDAP (permissions) |
| ADSEC.5005 | Only Tier 0 principals should control the AD CS configuration objects and CA servers (ESC5) | High | LDAP (permissions) |
| ADSEC.5006 | Authentication templates should include the certificate security extension (ESC9) | High | LDAP (permissions) |
| ADSEC.5007 | Certificate templates should not grant group membership to ordinary enrollees (ESC13) | High | LDAP (permissions) |
| ADSEC.5008 | Schema version 1 templates should not let ordinary users supply the subject (ESC15) | High | LDAP (permissions) |
| ADSEC.5009 | Templates that let the requester supply the subject should be limited to those who need them | Low | LDAP (permissions) |
| ADSEC.5010 | Published certificate templates should require RSA keys of at least 2048 bits | Medium | LDAP |
| ADSEC.5011 | CA certificates trusted in the forest should use strong keys and signatures | Medium | LDAP, SYSVOL |
| ADSEC.5012 | CAs should not accept subject alternative names from requesters (ESC6) | Critical | LDAP, CA server |
| ADSEC.5013 | Only Tier 0 principals should manage CAs or their certificates (ESC7) | High | LDAP, CA server |
| ADSEC.5014 | Certificate web enrollment should require HTTPS with extended protection (ESC8) | High | LDAP, CA server |
| ADSEC.5015 | CAs should require encrypted certificate requests over RPC (ESC11) | Medium | LDAP, CA server |
| ADSEC.5016 | CAs should include the certificate security extension (ESC16) | High | LDAP, CA server |
| ADSEC.5017 | CAs should not chase requester identities to a domain controller the client names (CVE-2026-54121) | Critical | LDAP, CA server |
| ADSEC.5018 | CAs should audit every category of Certificate Services events | Medium | LDAP, CA server |
| ADSEC.6001 | Group Policy should not allow LAN Manager password hashes to be stored | High | LDAP, SYSVOL |
| ADSEC.6002 | Only Tier 0 principals should be able to edit Group Policy objects | High | LDAP (permissions) |
| ADSEC.6003 | Group Policy objects should be owned by Tier 0 principals | Medium | LDAP (permissions) |
| ADSEC.6004 | Only Tier 0 principals should be able to link GPOs to the domain, the Domain Controllers OU or sites | High | LDAP (permissions) |
| ADSEC.6005 | Group Policy should not grant powerful user rights outside Tier 0 | High | LDAP, SYSVOL |
| ADSEC.6006 | Scheduled tasks set by Group Policy should be reviewed | Info | LDAP, SYSVOL |
| ADSEC.6007 | Scripts run by Group Policy should be changeable only by Tier 0 principals | High | LDAP, SYSVOL, script shares |
| ADSEC.6008 | Shortcuts deployed by Group Policy should point to files only Tier 0 principals can change | Medium | LDAP, SYSVOL, target shares |
| ADSEC.6009 | Group Policy should not turn on LLMNR | Medium | LDAP, SYSVOL |
| ADSEC.6010 | Group Policy should not store passwords using reversible encryption | Medium | LDAP, SYSVOL |
| ADSEC.6011 | Executable files created or changed in SYSVOL should be expected | Info | LDAP, SYSVOL |
| ADSEC.6012 | Group Policy should let only Tier 0 principals sign in to domain controllers | High | LDAP, SYSVOL |
| ADSEC.6013 | Group Policy should not add everyone to local Administrators or Remote Desktop Users | High | LDAP, SYSVOL |
| ADSEC.6014 | Only Tier 0 principals should be able to change Group Policy files in SYSVOL | High | LDAP, SYSVOL |
| ADSEC.6015 | Files and software deployed by Group Policy should come from places only Tier 0 principals can change | High | LDAP, SYSVOL, package shares |
| ADSEC.6016 | Users' logon scripts should be changeable only by Tier 0 principals | High | LDAP, NETLOGON, script shares |
| ADSEC.6017 | Group Policy should not weaken authentication and anonymous access settings | Medium | LDAP, SYSVOL |
| ADSEC.6018 | Group Policy should point computers to WSUS over HTTPS | Medium | LDAP, SYSVOL |
| ADSEC.6019 | Group Policy should turn on the audit subcategories that domain controllers need | Medium | LDAP, SYSVOL |
| ADSEC.7001 | The domain and forest functional levels should be Windows Server 2016 or later | Low | LDAP |
| ADSEC.7002 | Ordinary users should not be able to add computers to the domain | Medium | LDAP |
| ADSEC.7003 | Anonymous LDAP operations should be blocked | High | LDAP |
| ADSEC.7004 | Anonymous NSPI access should be blocked | Medium | LDAP |
| ADSEC.7005 | UPN and SPN uniqueness checks should be on | Medium | LDAP |
| ADSEC.7006 | Operator groups should stay protected by AdminSDHolder | Medium | LDAP |
| ADSEC.7008 | Passwords of smart-card-only accounts should rotate automatically | Low | LDAP |
| ADSEC.7009 | Every domain controller should have signed in to the domain recently | Low | LDAP |
| ADSEC.7010 | Domain controller account passwords should change regularly | High | LDAP |
| ADSEC.7011 | Domain controller accounts should be consistent | High | LDAP |
| ADSEC.7012 | SYSVOL should be replicated by DFS Replication, not FRS | Medium | LDAP |
| ADSEC.7013 | The legacy LAPS password attribute should be confidential | Medium | LDAP |
| ADSEC.7014 | Domain controllers should not run the Print Spooler | High | LDAP, DC services |
| ADSEC.7015 | Domain controllers should require LDAP signing | Medium | LDAP, DC registry |
| ADSEC.7016 | Domain controllers should require LDAP channel binding | Medium | LDAP, DC registry |
| ADSEC.7017 | Domain controllers should not allow vulnerable Netlogon secure channels (Zerologon) | Critical | LDAP, DC registry |
| ADSEC.7018 | DNS zones should not be transferable to any server | Medium | LDAP, DNS server |
| ADSEC.7019 | DNS zones should accept only secure dynamic updates | High | LDAP, DNS server |
| ADSEC.7020 | LDAP IP deny lists should be reviewed | Info | LDAP |
| ADSEC.7021 | Active Directory should be backed up regularly | High | LDAP (replication metadata) |
| ADSEC.7022 | The domain password and lockout policy should follow current guidance | Medium | LDAP |
| ADSEC.7023 | The tombstone and deleted object lifetimes should be at least 180 days | Low | LDAP |
| ADSEC.7024 | LDAP add and ownership protections and confidential attribute encryption should not be turned off | Medium | LDAP |
| ADSEC.7025 | List Object mode should not be turned on | Low | LDAP |
| ADSEC.7027 | The Active Directory Recycle Bin should be enabled | Low | LDAP |
| ADSEC.7028 | The domain should have at least two writable domain controllers | Medium | LDAP |
| ADSEC.7029 | Well-known containers should point to objects that exist | Low | LDAP |
| ADSEC.7030 | The schema should not contain the Java classes or classes that give everyone control of new objects | Medium | LDAP |
| ADSEC.7031 | Every active Windows computer should have a current LAPS password | Medium | LDAP |
| ADSEC.7032 | Domain controllers should not run the WebClient service | Medium | LDAP, DC services |
| ADSEC.7033 | Domain controllers should not accept SSL 3.0, TLS 1.0 or TLS 1.1 | Medium | LDAP, DC registry |
| ADSEC.7034 | Domain controllers should be restarted and updated regularly | Medium | LDAP, DC CIM |
| ADSEC.7035 | The domain should have relative identifiers left to issue | Low | LDAP |
| ADSEC.7036 | Domain controllers should protect LSASS and refuse weak authentication in their effective settings | High | LDAP |
| ADSEC.7037 | Domain controllers should audit NTLM authentication so that NTLM can be restricted | Medium | LDAP |
| ADSEC.8001 | Trust passwords should change regularly | Medium | LDAP |
| ADSEC.8002 | Forest trusts should not allow TGT delegation | Medium | LDAP |
| ADSEC.8003 | Outbound forest trusts should not accept SID history | High | LDAP |
| ADSEC.8004 | Trusts with other organisations should use selective authentication | Low | LDAP |
| ADSEC.8005 | Trusts should support AES and should not be downlevel | Medium | LDAP |
| ADSEC.9001 | Privileged group membership changes should be expected | Info | LDAP (replication metadata) |
| ADSEC.9002 | Accounts should not be made privileged for only a short time | Medium | LDAP (replication metadata) |
| ADSEC.9003 | Privileged accounts created recently should be expected | Info | LDAP |
| ADSEC.9004 | AdminSDHolder permissions should not have changed recently | Medium | LDAP (permissions) |
| ADSEC.9005 | Default permissions in the schema should not have changed recently | Medium | LDAP (permissions) |
| ADSEC.9006 | SID history should not contain privileged SIDs or SIDs of this domain | Critical | LDAP |
| ADSEC.9007 | SID history should not have changed recently | Medium | LDAP (replication metadata) |
| ADSEC.9008 | Only real domain controllers should be registered as domain controllers | Critical | LDAP |
| ADSEC.9009 | Changes to the default domain and domain controller policies should be expected | Info | LDAP (replication metadata) |
| ADSEC.9010 | Directory console context menus should not run programs | High | LDAP |
| ADSEC.9011 | Account and group names should not contain hidden characters | Low | LDAP |
| ADSEC.9012 | No two accounts or groups should have names that look the same | Medium | LDAP |
| ADSEC.9013 | Objects created recently should be expected | Info | LDAP |
| ADSEC.9014 | Passwords should not be marked as changed without being changed | Medium | LDAP |
| ADSEC.9015 | No account should have a user principal name equal to another account's name | Medium | LDAP |
| ADSEC.9016 | There should be no replication conflict objects | Low | LDAP |
| ADSEC.9501 | The seamless SSO account key should be rolled over regularly | Medium | LDAP |
| ADSEC.9502 | The seamless SSO account should use AES only | Medium | LDAP |
| ADSEC.9503 | The seamless SSO account should not allow resource-based constrained delegation | High | LDAP |
| ADSEC.9504 | No account should be allowed to delegate to the seamless SSO account | High | LDAP |
| ADSEC.9505 | The Microsoft Entra Kerberos server key should be rotated regularly | Medium | LDAP |
| ADSEC.9506 | Privileged accounts should not be synchronised to Microsoft Entra ID | Medium | LDAP |

ID ranges: 1xxx accounts and passwords · 2xxx Kerberos and delegation · 3xxx privileged access · 4xxx permissions and ownership · 5xxx AD CS · 6xxx Group Policy · 7xxx domain controller and protocol hardening · 8xxx trusts · 9xxx change detection · 95xx hybrid identity.

### Covered by Maester's built-in checks

This pack does not repeat what Maester's built-in Active Directory tests already check: SMBv1 (AD-DC-02), SMB
signing (AD-DC-04), Group Policy Preferences passwords (AD-GPOREP-17), krbtgt password age (AD-KRBTGT-01), trust SID
filtering (AD-TRUST-04), unconstrained delegation (AD-USER-29, AD-DCOMP-01), Domain Admins with SPNs (AD-SPN-12),
gMSA password readers (AD-MSA-02), and DNS zone write access (AD-DNS-20). AD-CS-01 asks for a review of published
templates with risky settings; `ADSEC.5001` goes further and works out who can enroll.

## Settings, permissions and results

See the [guide](https://maester.dev/docs/packs/ad-security) for the settings (exclusions, extra Tier 0 principals
and time thresholds), the rights each kind of check needs, and how results are reported.
