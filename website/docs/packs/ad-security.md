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

The pack ships with Maester and is on by default. Its ID is `maester.ad-security` and its code is `ADSEC`. Its tests
are `ADSEC.<n>`, for example `ADSEC.1001`; there is no `MP.` prefix, because the pack is part of Maester. It needs no
`Install-MtPack`, and `Get-MtPack` lists it.

The pack adds to Maester's [built-in Active Directory tests](../advanced/active-directory.md) (`AD-*`); it does not
replace them. Where a built-in test already checks something, the pack leaves it out (see
[Checks](#checks)).

## Run it

```powershell
Connect-Maester -Service ActiveDirectory, ADSEC.Ldap
Invoke-Maester                             # Maester's tests, the built-in AD tests and this pack
Invoke-Maester -Pack ADSEC -SkipBuiltIn    # this pack only
Invoke-MtTest -Id 'ADSEC.*'                # this pack only, in a session that is already connected
```

`-Suite` picks single areas, for example `Invoke-Maester -Suite ADSEC.CertificateServices, ADSEC.GroupPolicy`. The
suites are `ADSEC.Accounts`, `ADSEC.Kerberos`, `ADSEC.PrivilegedAccess`, `ADSEC.Permissions`,
`ADSEC.CertificateServices`, `ADSEC.GroupPolicy`, `ADSEC.Domain`, `ADSEC.Trusts`, `ADSEC.ChangeDetection` and
`ADSEC.Hybrid`. Every check is tagged `ADSEC` and the name of its area.

Like the built-in Active Directory tests, the pack's checks run only once `ADSEC.Ldap` is connected. In a run that
connects only to Microsoft Graph they are marked not run, with the reason, never failed. To leave the pack
out even when you connect to Active Directory, turn it off in `maester-config.json`:

```json
{ "Packs": [ { "Id": "maester.ad-security", "Enabled": false } ] }
```

Checks that read servers directly, rather than the directory, are tagged `Remote`, and those that read Group Policy
files are tagged `SYSVOL`. To leave them out, run with `-ExcludeTag Remote` or `-ExcludeTag SYSVOL`.

## Connect

The pack reads Active Directory over its own LDAP connection, the `ADSEC.Ldap` service. Maester's `ActiveDirectory`
connection belongs to the built-in tests and keeps its credential to itself, so the pack opens a second connection
to the same domain controller. Connect both services in one call, so the pack can use the domain controller and TLS
mode that Maester's connection chose:

```powershell
Connect-Maester -Service ActiveDirectory, ADSEC.Ldap
```

By default both connections sign in as the current Windows user. When you give Maester a credential, give the pack
the same one, or the pack reads the directory as a different account from the built-in tests:

```powershell
$cred = Get-Credential
Connect-Maester -Service ActiveDirectory, ADSEC.Ldap `
    -ActiveDirectoryServer dc01.contoso.com -ActiveDirectoryCredential $cred `
    -ServiceSetting @{ 'ADSEC.Ldap' = @{ Credential = $cred } }
```

To read a different domain controller from Maester's, add `Server` to the pack's settings:
`-ServiceSetting @{ 'ADSEC.Ldap' = @{ Server = 'dc02.contoso.com' } }`. The server can also come from
`Connections."ADSEC.Ldap".Server` in `maester-config.json` or the `MAESTER_ADSEC_LDAP_SERVER` environment variable.
A credential is never read from the config file.

`ADSEC.Ldap` is a pack service, so `Connect-Maester -Service All` does not connect it: name it. `Disconnect-Maester`
disconnects it, and closes any SYSVOL and CIM sessions it opened.

The pack needs Windows, because .NET reads SIDs and access control lists only there. On Linux and macOS,
`ADSEC.Ldap` reports this instead of connecting, and the pack's checks are not run.

### How the pack signs in

| What the pack reads | How it connects | Who it signs in as |
| --- | --- | --- |
| The directory (LDAP) | The domain controller Maester resolved (or `Server`), with Maester's TLS mode: LDAPS on port 636, or StartTLS on port 389. When Maester's mode is `None`, the pack still signs and seals the session. | The credential, when given; otherwise the current Windows user. Always Negotiate (Kerberos, or NTLM when Kerberos is not available). |
| Group Policy files (SYSVOL) | `\\<domain controller>\SYSVOL` over SMB. | The current Windows user first. Only if that fails, and a credential was given, an SMB session as that account. The session is closed again if it does not help. |
| Scripts, shortcut targets and packages on other shares (6007, 6008, 6015, 6016) | The paths Group Policy and user accounts point to, over SMB. | The current Windows user. |
| CA servers, domain controller registry and services, DNS servers | CIM over WinRM, falling back to DCOM, and the administrative share. One session per server, kept for the run. | The credential, when given; otherwise the current Windows user. |

### How this differs from the built-in Active Directory tests

| | Built-in tests (`AD-*`) | This pack (`ADSEC.*`) |
| --- | --- | --- |
| Services to connect | `ActiveDirectory` | `ActiveDirectory` and `ADSEC.Ldap` |
| Choosing the target | `-ActiveDirectoryForest`, `-ActiveDirectoryDomain` or `-ActiveDirectoryServer`, or discovery | The domain controller Maester's connection resolved, or the `Server` setting |
| Authentication | `-ActiveDirectoryAuthMode`: Negotiate, Kerberos, NTLM or Basic | Negotiate only |
| TLS | `-ActiveDirectoryTlsMode`: Auto, Ldaps, StartTls, or None for isolated labs | Follows Maester's connection; without TLS, signing and sealing stay on |
| Certificate validation | `-ActiveDirectorySkipCertificateCheck` | Follows Maester's connection |
| Credential | `-ActiveDirectoryCredential` | `-ServiceSetting @{ 'ADSEC.Ldap' = @{ Credential = $cred } }`, given separately |
| SYSVOL | Maester's credential (or the current user) over SMB; `smbclient` on Linux and macOS | Current Windows user, then an SMB session with the pack's credential if needed |
| Servers | PowerShell remoting (WSMan) with Maester's credential; PSWSMan on Linux and macOS | CIM over WinRM, then DCOM, with the pack's credential |
| Platforms | Windows, Linux and macOS | Windows only. On Linux and macOS `ADSEC.Ldap` does not connect, so the checks are not run |

So that the two sets of results describe the same directory as seen by the same account:

- Connect both services in the same `Connect-Maester` call.
- Pass the same credential to both, or to neither.
- Basic authentication and `-ActiveDirectoryForceUnsigned` apply only to the built-in tests. With them, the pack
  still signs in with Negotiate, and its connection stays signed.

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
setting says which one (see [Settings](#settings)). A check's severity is never lower than the level the ANSSI
checklist gives the condition it finds.

## Report an issue

Raise problems with a check's result, text or remediation in
[maester365/maester](https://github.com/maester365/maester/issues), with the check's ID.
