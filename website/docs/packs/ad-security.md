---
title: Active Directory Security pack
description: 189 security checks for on-premises Active Directory, from accounts and Kerberos to AD CS, Group Policy and domain controller hardening.
sidebar:
  order: 5
---

# Active Directory Security pack

This pack checks the security of on-premises Active Directory: accounts and passwords, Kerberos and delegation,
privileged access, permissions and ownership, Active Directory Certificate Services (AD CS), Group Policy, domain
controller and protocol hardening, trusts, change detection and hybrid identity. It has 189 checks. Each result
says what was found, why it matters and how to fix it, and lists the objects involved.

The pack ships with Maester and is on by default. It is in **preview** in Maester 3.1: checks, their severities and
their results may still change, and we welcome reports of noisy or wrong results. Its ID is `maester.ad-security` and its code is `ADSEC`. Its tests
are `ADSEC.<n>`, for example `ADSEC.1001`; there is no `MP.` prefix, because the pack is part of Maester. It needs no
`Install-MtPack`, and `Get-MtPack` lists it.

The pack adds to Maester's [built-in Active Directory tests](../advanced/active-directory.md) (`AD-*`); it does not
replace them. Where a built-in test already checks something, the pack leaves it out (see
[Checks](#checks)).

## Run it

```powershell
Connect-Maester -Service ActiveDirectory
Invoke-Maester                             # Maester's tests, the built-in AD tests and this pack
Invoke-Maester -Pack ADSEC -SkipBuiltIn    # this pack only
Invoke-MtTest -Id 'ADSEC.*'                # this pack only, in a session that is already connected
```

`-Suite` picks single areas, for example `Invoke-Maester -Suite ADSEC.CertificateServices, ADSEC.GroupPolicy`. The
suites are `ADSEC.Accounts`, `ADSEC.Kerberos`, `ADSEC.PrivilegedAccess`, `ADSEC.Permissions`,
`ADSEC.CertificateServices`, `ADSEC.GroupPolicy`, `ADSEC.Domain`, `ADSEC.Trusts`, `ADSEC.ChangeDetection` and
`ADSEC.Hybrid`. Every check is tagged `ADSEC` and the name of its area.

Like the built-in Active Directory tests, the pack's checks run only once Active Directory is connected, and only
on Windows. In a run that connects only to Microsoft Graph, or on Linux or macOS, they are marked not run, with the
reason, never failed. To leave the pack
out even when you connect to Active Directory, turn it off in `maester-config.json`:

```json
{ "Packs": [ { "Id": "maester.ad-security", "Enabled": false } ] }
```

Checks that read servers directly, rather than the directory, are tagged `Remote`, and those that read Group Policy
files are tagged `SYSVOL`. To leave them out, run with `-ExcludeTag Remote` or `-ExcludeTag SYSVOL`.

## Connect

The pack has no connection of its own. It reads the directory over Maester's Active Directory connection: the same
domain controller, authentication mode, TLS mode and credential as the built-in tests, so the two sets of results
describe the same directory as seen by the same account. Connect once:

```powershell
Connect-Maester -Service ActiveDirectory
# or, as another account and against a chosen domain controller
Connect-Maester -Service ActiveDirectory -ActiveDirectoryServer dc01.contoso.com -ActiveDirectoryCredential (Get-Credential)
```

### How the pack signs in

| What the pack reads | How it connects | Who it signs in as |
| --- | --- | --- |
| The directory (LDAP) | Maester's Active Directory connection (`New-MtADLdapConnection`): the same domain controller, authentication mode and TLS mode. | The credential given to `Connect-Maester`, when given; otherwise the current Windows user. |
| Group Policy files (SYSVOL) | `\\<domain controller>\SYSVOL` over SMB. | The Windows user running Maester. |
| Scripts, shortcut targets and packages on other shares (6007, 6008, 6015, 6016) | The paths Group Policy and user accounts point to, over SMB. | The Windows user running Maester. |
| CA servers, domain controller registry and services, DNS servers | CIM over WinRM, falling back to DCOM, and the administrative share. One attempt per server per run. | The Windows user running Maester. |

The credential reaches LDAP only. To read SYSVOL and the servers as another account, start PowerShell with
`runas /netonly /user:CONTOSO\admin pwsh` and connect from there. When SYSVOL cannot be read, the pack says so
once when it connects.

### Server checks

Some checks read settings that only the server has: Zerologon protection (7017), LDAP signing and channel binding
(7015, 7016), the Print Spooler and WebClient services (7014, 7032), TLS versions and uptime (7033, 7034), DNS zone
transfers and updates (7018, 7019) and the CA settings behind ESC6, ESC7, ESC8, ESC11, ESC16 and CVE-2026-54121
(5012 to 5017). They need local administrator rights on each server.

The pack tries each server once per run. If the server refuses the account, the pack writes one warning, skips that
server in every later check at once, and the checks report the server as not read (**Investigate**), never as a
pass. DCOM is not tried after WinRM refused the account. A run as an account without those rights is therefore
quick, but those checks are not answered: run as a Tier 0 administrator to answer them.

Reaching every domain controller and CA over WinRM and reading their registry looks like lateral movement to
Microsoft Defender for Identity and other detection tools. Tell your security operations team before the first run,
or leave the server checks out with `-ExcludeTag Remote`.

### How this differs from the built-in Active Directory tests

| | Built-in tests (`AD-*`) | This pack (`ADSEC.*`) |
| --- | --- | --- |
| Connection | `Connect-Maester -Service ActiveDirectory` | The same connection |
| SYSVOL | Maester's credential (or the current user) over SMB; `smbclient` on Linux and macOS | The Windows user running Maester |
| Servers | PowerShell remoting (WSMan) with Maester's credential; PSWSMan on Linux and macOS | CIM over WinRM, then DCOM, as the Windows user running Maester |
| Platforms | Windows, Linux and macOS | Windows |

## Permissions

The pack only reads; it never changes the directory or a server. How much it can see depends on the account:

| Needs (in the check list) | What it reads | Rights |
| --- | --- | --- |
| LDAP | Objects and attributes in the domain, configuration and schema partitions | Any domain user can read most of them. Some attributes are confidential or hidden from ordinary users. |
| LDAP (permissions) | Security descriptors: owners and permissions | Read permissions on the objects. Some protected objects hide them from ordinary users. |
| LDAP (replication metadata) | When attributes and group memberships last changed | Read access to the objects' metadata |
| SYSVOL, NETLOGON, script, target or package shares | Group Policy files and the files they point to | Read access to the shares and files |
| CA server, DC registry, DC services, DC CIM, DNS server | Settings read from those servers over CIM and the administrative share | Administrator rights on those servers |

For complete results, run as an account that can read the whole directory and the servers, for example a Tier 0
administrator on a privileged access workstation. With less, a check that cannot see what it needs reports
**Investigate** or **Skipped**, never a pass, and says what it could not read. Each check also declares what it reads
in its `Permission` attribute, in the same format as the built-in tests (see
[Active Directory permission model](../advanced/active-directory.md#active-directory-permission-model)).

## Settings

Set these in `GlobalSettings` in `maester-config.json`:

| Setting | Default | Meaning |
| --- | --- | --- |
| `ADSEC.Exclusions` | `{}` | Objects a check leaves out, keyed by test ID: distinguished names, SIDs or sAMAccountNames, and for the server checks CA names, host names or DNS zone names. Record why for each one. |
| `ADSEC.ExtraTier0Sids` | `[]` | SIDs of further principals to treat as Tier 0, beyond the groups Active Directory protects: for example a PAM tool's service account. |
| `ADSEC.StalePasswordDays` | `1095` | Age after which a user's password counts as old (1006, 1013). Follows ANSSI's three-year rule for dormant accounts; it is not a forced-expiry interval. |
| `ADSEC.AdminPasswordDays` | `1095` | Age after which a privileged account's password counts as old (1014, 3002). Follows ANSSI's three-year limit for privileged accounts. |
| `ADSEC.ComputerPasswordDays` | `45` | Age after which a computer account's password counts as old (1010). Follows ANSSI's 45-day limit for servers. |
| `ADSEC.InactiveDays` | `45` | Days without sign-in after which a privileged account or a gMSA counts as unused (3003, 1017). Follows ISM-1404 and ISM-1648. |
| `ADSEC.BackupDays` | `7` | Days after which a naming context without a newer backup counts as not backed up (7021). |
| `ADSEC.ReviewGroups` | `[]` | Groups whose members outside Tier 0 are listed by 3021, beside Group Policy Creator Owners: sAMAccountNames or distinguished names, for example hypervisor administrators. |
| `ADSEC.PasswordAgeResetAllUsers` | `false` | Have 9014 check every enabled user account, not only Tier 0, `adminCount` and service accounts. It reads each account's replication metadata, so it is slow in large domains. |
| `ADSEC.MaxPrivilegedAccounts` | `50` | The most enabled Tier 0 user accounts 3011 accepts. |
| `ADSEC.ChangeWindowDays` | `30` | Days the change-detection checks look back over (6011, 9001 to 9005, 9007, 9009 and 9013). |
| `ADSEC.MaxRows` | `50` | The most objects a result table shows. |

```json
{
  "GlobalSettings": {
    "ADSEC.Exclusions": {
      "ADSEC.4001": [ "CONTOSO\\MSOL_0123456789ab" ]
    }
  }
}
```

## Results

A check that cannot read what it needs (permissions hidden from the account, SYSVOL or a server out of reach) reports
**Investigate** or **Skipped**, never a pass. Servers that cannot be reached are named in the result.

*Tier 0* means the direct and nested members of the groups Active Directory protects with AdminSDHolder
(Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus Key Admins,
Enterprise Key Admins, the domain controller groups, the built-in Administrator and krbtgt, and any SIDs in
`ADSEC.ExtraTier0Sids`. Accounts and groups that are Tier 0 only through an operator group (Account, Server, Print or
Backup Operators) are protected as Tier 0, but when they hold a permission it is still reported: Microsoft recommends
keeping those groups empty, and `ADSEC.3007` lists their members.

## Checks

| Range | Area | Checks |
| --- | --- | --- |
| 1001-1024 | Accounts and passwords | 24 |
| 2001-2014 | Kerberos and delegation | 14 |
| 3001-3026 | Privileged access | 26 |
| 4001-4026 | Permissions and ownership | 26 |
| 5001-5018 | AD CS (ESC1 to ESC16 and related) | 18 |
| 6001-6019 | Group Policy | 19 |
| 7001-7037 | Domain controllers and protocols | 35 |
| 8001-8005 | Trusts | 5 |
| 9001-9016 | Change detection | 16 |
| 9501-9506 | Hybrid identity | 6 |

The full list, with each check's severity and what it needs, is in the pack's
[README](https://github.com/maester365/maester/tree/main/packs/ad-security#checks). Each check's page in the report
explains what it looks for, how to fix what it finds, and links to the guidance it follows.

The pack does not repeat what the built-in tests already check: SMBv1 (AD-DC-02), SMB signing (AD-DC-04), Group
Policy Preferences passwords (AD-GPOREP-17), krbtgt password age (AD-KRBTGT-01), trust SID filtering (AD-TRUST-04),
unconstrained delegation (AD-USER-29, AD-DCOMP-01), Domain Admins with SPNs (AD-SPN-12), gMSA password readers
(AD-MSA-02) and DNS zone write access (AD-DNS-20).

## How the checks were written

Every check was written from scratch for Maester. No code or text was taken from other products. What each check
looks for, and the values it accepts, come from published reference documents:

- Microsoft's documentation of Active Directory, AD CS, Group Policy and Windows security, and its security advisories
- NIST SP 800-63B-4, *Digital Identity Guidelines: Authentication and Authenticator Management*
- ASD, CISA and NSA, *Detecting and mitigating Active Directory compromises*
- The ASD [Information Security Manual](https://www.cyber.gov.au/ism) (ISM)
- ANSSI, [*Active Directory security checklist*](https://cert.cyber.gouv.fr/uploads/ad_checklist.html)
- The CIS Microsoft Windows Server 2025 Benchmark (Domain Controller profile), cited by recommendation number only
- [MITRE ATT&CK](https://attack.mitre.org) v20.1, for the techniques each check addresses
- Published research on AD CS, *Certified Pre-Owned*, for the ESC names of certificate attack paths

Where the sources set a value, such as a password age or an inactivity limit, the default follows them, and the
setting says which one (see [Settings](#settings)). Severities follow Maester's
[attribute rubric](../writing-tests/attribute-rubric.md), the same as the built-in tests.

## Report an issue

Raise problems with a check's result, text or remediation in
[maester365/maester](https://github.com/maester365/maester/issues), with the check's ID.
