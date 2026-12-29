---
title: Active Directory Advanced Topics
sidebar:
  label: Active Directory
  order: 1
---

For further security checks of on-premises Active Directory (privileged access, permissions, AD CS, Group Policy
and domain controller hardening), see the [Active Directory Security pack](../packs/ad-security.md), which ships with
Maester. It uses the same connection; see [How this differs from the built-in Active Directory tests](../packs/ad-security.md#how-this-differs-from-the-built-in-active-directory-tests).

## LDAP Connection Protection

Active Directory LDAP connections use TLS by default. `Auto`, `Ldaps`, and `StartTls` retain their existing behavior. The explicit `None` mode and unencrypted-bind switches are lab-only; see [AD connection troubleshooting](/docs/connect-maester/ad-connection-troubleshooting/) for parameters and examples.

TLS provides connection confidentiality and integrity and authenticates the server certificate. SASL sealing provides confidentiality; SASL signing provides integrity, not encryption. Disabling TLS and SASL sealing exposes LDAP queries and results to observation, while disabling signing also permits in-transit tampering. Basic/simple bind without TLS sends the password on the wire and does not authenticate the server; an explicitly named server is not proof of server identity. Negotiate, Kerberos, and NTLM exchange authentication tokens, not clear-text passwords. NTLM challenge-response material can be relayed or subjected to offline password cracking.

These LDAP settings do not disable SMB/SYSVOL or WSMan protection. A domain controller's stronger-authentication or signing policy may reject an unencrypted bind; Maester does not change client or domain-controller policy to work around that rejection.

# Active Directory Permission Model

- Version: 3.0
- Methodology: Extracted from `[MaesterTest] Permission` attribute on each AD test
- Total tests: 255
- Format: `<Service>:<Kind>:<Name>`

The permission model documents the exact minimum permissions each built-in AD test requires. It does not describe human role names (e.g., Domain Admin); it describes the technical permission a test needs to retrieve its data.

The permission examples and behavior notes below describe the existing built-in
checks and collectors. For new Active Directory LDAP reads, first reuse an existing
check or collector when it already meets the requirement; otherwise prefer the
exported [Active Directory query API](./ad-query-collection.md). That API does not
replace the existing collectors or cover non-LDAP data such as SYSVOL files, CIM,
SMB or remoting.

## Permission Format

Every AD test declares its permissions via the `[MaesterTest]` `Permission` attribute as one or more strings in this format:

```
<Service>:<Kind>:<Name>
```

| Segment | Description | Examples |
|---|---|---|
| `Service` | Service registry name the test also lists in `Service` | `ActiveDirectory`, `Graph`, `Azure` |
| `Kind` | Kind of grant for that service | `Ldap`, `Cim`, `File`, `Remoting`, `Group` |
| `Name` | Permission as the product spells it (everything after the second colon) | `domainDNS.msDS-Behavior-Version:ReadProperty`, `SYSVOL:Read`, `Microsoft.PowerShell` |

### AND / OR semantics

- **Array elements are AND** — the identity needs every element.
- **Pipe `|` inside an element is OR** — any one alternative is enough, least privileged first.

```powershell
# Both required
Permission = ('ActiveDirectory:Ldap:user:ReadProperty', 'ActiveDirectory:Ldap:group:ReadProperty')

# Either sufficient
Permission = 'ActiveDirectory:Ldap:domainDNS.name:ReadProperty | ActiveDirectory:Ldap:domainDNS:ReadProperty'

# (One domain attribute OR another) AND group access
Permission = ('ActiveDirectory:Ldap:domainDNS.name:ReadProperty | ActiveDirectory:Ldap:domainDNS:ReadProperty',
              'ActiveDirectory:Ldap:group:ReadProperty')
```

Use parenthesized constant lists `('a', 'b')` in the attribute, not `@('a', 'b')`.

### Examples

| Test | Permission string | What it means |
|---|---|---|
| `AD-DOM-01` | `ActiveDirectory:Ldap:domainDNS.name:ReadProperty` | Read the `name` attribute on the `domainDNS` object via LDAP |
| `AD-DACL-01` | `ActiveDirectory:Ldap:*.ntSecurityDescriptor:ReadControl` | Read `ntSecurityDescriptor` (with DACL) on all object classes via LDAP |
| `AD-GPO-01` | `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty` | Read GPO LDAP metadata |
| `AD-GPO-01` | `ActiveDirectory:File:SYSVOL:Read` | Read GPO files from SYSVOL share |
| `AD-DNS-01` | `ActiveDirectory:Cim:root\MicrosoftDNS:MicrosoftDNS_Zone:Read` | Read DNS zone data via CIM |
| `AD-DNS-01` | `ActiveDirectory:Remoting:Microsoft.PowerShell` | Execute commands via PowerShell remoting endpoint |
| `AD-DC-02` | `ActiveDirectory:Cim:root\Microsoft\Windows\SMB:MSFT_SmbServerConfiguration:Read` | Read SMB configuration via CIM |

These are technical permission strings, not human role names. A test that requires `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty` needs the technical ability to read that specific GPO attribute; it does not require membership in a built-in administrative group.

## Querying Test Permissions

Every AD test declares its permissions via the `[MaesterTest] Permission` attribute. You can query them dynamically:

```powershell
Import-Module Maester -Force
$test = Get-MtTest -Path ./tests/ad/domain/Test.AD-DOM-01.ps1
$test.Permission  # outputs: ActiveDirectory:Ldap:domainDNS.name:ReadProperty
```

Or discover all AD test permissions in bulk:

```powershell
Get-ChildItem ./tests/ad -Recurse -Filter 'Test.AD-*.ps1' | ForEach-Object {
    $test = Get-MtTest -Path $_.FullName
    [PSCustomObject]@{
        Id = $test.Id
        Permissions = $test.Permission -join '; '
    }
}
```

The `ADPermissionValidation.Tests.ps1` unit test validates that every AD test's `Permission` attribute parses without engine errors. Run it to verify the model:

```powershell
Invoke-Pester ./powershell/tests/general/ADPermissionValidation.Tests.ps1
```

## Active Directory Permission Kinds

| Kind | Name format | Example |
|---|---|---|
| `Ldap` | `[<partition>/]<objectClass>[.<attribute>]:<right>` | `ActiveDirectory:Ldap:Configuration/*:ReadProperty` |
| `Cim` | `<namespace>:<class>:<right>` | `ActiveDirectory:Cim:root\MicrosoftDNS:MicrosoftDNS_Zone:Read` |
| `File` | `<share>:<right>` | `ActiveDirectory:File:SYSVOL:Read` |
| `Remoting` | `<endpoint>` | `ActiveDirectory:Remoting:Microsoft.PowerShell` |
| `Group` | `<group name>` | `ActiveDirectory:Group:Remote Management Users` |

For LDAP, the optional partition is `Configuration` or `Schema`; omitted means the domain. `objectClass.attribute` reads one attribute; omitting `.attribute` reads all attributes of that object class.

## Tests Requiring Elevated Privileges

A standard **authenticated user** (Domain User) can read most LDAP attributes on most objects via the default security descriptor. The following tests require privileges **beyond** what a standard Domain User holds by default.

### DACL Tests (18 tests)

| Tests | Required Permission | Why It Requires Elevation |
|---|---|---|
| AD-DACL-01 through AD-DACL-18 | `ActiveDirectory:Ldap:*.ntSecurityDescriptor:ReadControl` | Reading the DACL portion of `ntSecurityDescriptor` is restricted. Standard users can read the owner and group, but not the full DACL. |

### DNS Tests (19 tests)

| Tests | Required Permissions | Why It Requires Elevation |
|---|---|---|
| AD-DNS-01 through AD-DNS-19 | `ActiveDirectory:Cim:root\MicrosoftDNS:MicrosoftDNS_Zone:Read`, `ActiveDirectory:Remoting:Microsoft.PowerShell` | Remote CIM/WMI access and PowerShell remoting both require administrative or specific group membership. |

### DC Management Tests (3 tests)

| Tests | Required Permissions | Why It Requires Elevation |
|---|---|---|
| AD-DC-02, AD-DC-03, AD-DC-04 | `ActiveDirectory:Cim:root\Microsoft\Windows\SMB:MSFT_SmbServerConfiguration:Read`, `ActiveDirectory:Remoting:Microsoft.PowerShell` | Remote CIM access for SMB server configuration and PowerShell remoting execution require elevated access. |

### GPO Tests (22 tests)

| Tests | Required Permission | Why It May Require Elevation |
|---|---|---|
| AD-GPO-01 through AD-GPO-02 and AD-GPO-04; AD-GPOL-01 through AD-GPOL-05; AD-GPOREP-01, 03, 05-07, 09-10, 12, 14-15 and 17; AD-GPOS-02, AD-GPOS-04 and AD-GPOS-08 | `ActiveDirectory:File:SYSVOL:Read` | Reading files from the `\\domain\SYSVOL` share. While Authenticated Users typically receive read access to SYSVOL, this is filesystem access separate from LDAP and may be restricted in hardened environments. |

**Summary:** 64 of 255 AD tests (about 25%) require privileges beyond a standard authenticated user. The remaining 191 tests can run with standard Domain User LDAP read access.

## Category Summary

| Category | Tests | Required permissions |
|---|---|---|
| `cfg` | AD-CFG-01 through AD-CFG-24 | `ActiveDirectory:Ldap:Configuration/*:ReadProperty` |
| `comp` | AD-COMP-01, AD-COMP-03 through AD-COMP-08 | `ActiveDirectory:Ldap:computer:ReadProperty`; COMP-04 also needs `ActiveDirectory:Ldap:nTDSDSA:ReadProperty` |
| `dacl` | AD-DACL-01 through AD-DACL-18 | `ActiveDirectory:Ldap:*.ntSecurityDescriptor:ReadControl` |
| `dc` | AD-DC-01 through AD-DC-08 | `ActiveDirectory:Ldap:nTDSDSA:ReadProperty`; AD-DC-02 through AD-DC-04 also need `ActiveDirectory:Cim:root\Microsoft\Windows\SMB:MSFT_SmbServerConfiguration:Read` and `ActiveDirectory:Remoting:Microsoft.PowerShell` |
| `dcd` | AD-DCD-01 through AD-DCD-04 | `ActiveDirectory:Ldap:nTDSDSA:ReadProperty` |
| `dcomp` | AD-DCOMP-01, AD-DCOMP-03, AD-DCOMP-04, AD-DCOMP-06 through AD-DCOMP-08 | `ActiveDirectory:Ldap:computer:ReadProperty`; DCOMP-01/03 also read `nTDSDSA` and the three managed service account classes |
| `dfsr` | AD-DFSR-01 | `ActiveDirectory:Ldap:domainDNS.distinguishedName:ReadProperty` |
| `dns` | AD-DNS-01 through AD-DNS-19 | `ActiveDirectory:Cim:root\MicrosoftDNS:MicrosoftDNS_Zone:Read`, `ActiveDirectory:Remoting:Microsoft.PowerShell` |
| `dom` | AD-DOM-01 through AD-DOM-08 | `ActiveDirectory:Ldap:domainDNS:ReadProperty` |
| `doms` | AD-DOMS-01 | `ActiveDirectory:Ldap:domainDNS:ReadProperty` |
| `feat` | AD-FEAT-01 through AD-FEAT-02 | `ActiveDirectory:Ldap:msDS-OptionalFeature:ReadProperty` |
| `fgpp` | AD-FGPP-01 through AD-FGPP-04 | `ActiveDirectory:Ldap:msDS-PasswordSettings:ReadProperty` |
| `for` | AD-FOR-01 through AD-FOR-04 | `ActiveDirectory:Ldap:crossRef:ReadProperty` |
| `fors` | AD-FORS-01 through AD-FORS-04 | `ActiveDirectory:Ldap:crossRef:ReadProperty` |
| `gchg` | AD-GCHG-01 | `ActiveDirectory:Ldap:group:ReadProperty` |
| `gmc` | AD-GMC-01 through AD-GMC-11 | `ActiveDirectory:Ldap:group:ReadProperty`; GMC-01 also needs `ActiveDirectory:Ldap:group.member:ReadProperty` |
| `gpo` | AD-GPO-01 through AD-GPO-02, and AD-GPO-04 | `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty`, `ActiveDirectory:File:SYSVOL:Read` |
| `gpol` | AD-GPOL-01 through AD-GPOL-05 | `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty`, `ActiveDirectory:File:SYSVOL:Read` |
| `gporep` (Group Policy settings) | AD-GPOREP-01, 03, 05-07, 09-10, 12, 14-15, and 17 | `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty`, `ActiveDirectory:File:SYSVOL:Read` |
| `gpos` | AD-GPOS-02, AD-GPOS-04, and AD-GPOS-08 | `ActiveDirectory:Ldap:groupPolicyContainer.gPCFileSysPath:ReadProperty`, `ActiveDirectory:File:SYSVOL:Read` |
| `grp` | AD-GRP-01 through AD-GRP-10 | `ActiveDirectory:Ldap:group:ReadProperty` |
| `krbtgt` | AD-KRBTGT-01 through AD-KRBTGT-03 | `ActiveDirectory:Ldap:user:ReadProperty` |
| `msa` | AD-MSA-01 | `ActiveDirectory:Ldap:msDS-GroupManagedServiceAccount:ReadProperty` |
| `ou` | AD-OU-01 through AD-OU-05 | `ActiveDirectory:Ldap:organizationalUnit:ReadProperty` |
| `print` | AD-PRINT-01 | `ActiveDirectory:Ldap:printQueue:ReadProperty` |
| `pwdpol` | AD-PWDPOL-01 through AD-PWDPOL-07 | `ActiveDirectory:Ldap:domainDNS:ReadProperty` |
| `repl` | AD-REPL-01 through AD-REPL-02 | `ActiveDirectory:Ldap:nTDSConnection:ReadProperty` |
| `rootdse` | AD-ROOTDSE-01 through AD-ROOTDSE-03 | `ActiveDirectory:Ldap:domainDNS:ReadProperty` |
| `sch` | AD-SCH-01 through AD-SCH-05 | `ActiveDirectory:Ldap:attributeSchema:ReadProperty` |
| `site` | AD-SITE-01 through AD-SITE-05 | `ActiveDirectory:Ldap:site:ReadProperty` |
| `spn` | AD-SPN-01 through AD-SPN-13 | `ActiveDirectory:Ldap:computer:ReadProperty`, `ActiveDirectory:Ldap:user:ReadProperty` |
| `sub` | AD-SUB-01 through AD-SUB-11 | `ActiveDirectory:Ldap:subnet:ReadProperty` |
| `trust` | AD-TRUST-01 through AD-TRUST-07 | `ActiveDirectory:Ldap:trustedDomain:ReadProperty` |
| `user` | AD-USER-01 through AD-USER-29 | `ActiveDirectory:Ldap:user:ReadProperty` |

## Retired GPO test IDs

The consolidated tests keep the surviving ID; retired IDs no longer have standalone tests. Update `TestSettings`, ID-based selections and exclusions that name them. Historical `-Tag` and `-ExcludeTag` selectors redirect to the consolidated checks through the generated legacy-tag table; this does not migrate parameter or severity overrides.

| Retired ID | Consolidated into |
|---|---|
| AD-GPO-03 | AD-GPO-02 |
| AD-GPO-05 | AD-GPO-04 |
| AD-GPOS-01 | AD-GPO-01 |
| AD-GPOS-03 | AD-GPOS-02 |
| AD-GPOS-05, AD-GPOS-06, AD-GPOS-07 | AD-GPOS-04 |
| AD-GPOS-09 | AD-GPOS-08 |
| AD-GPOL-06 | AD-GPOL-03 |
| AD-GPOREP-02 | AD-GPOREP-01 |
| AD-GPOREP-04 | AD-GPOREP-03 |
| AD-GPOREP-08 | AD-GPOREP-07 |
| AD-GPOREP-11 | AD-GPOREP-10 |
| AD-GPOREP-13 | AD-GPOREP-12 |
| AD-GPOREP-16 | AD-GPOREP-15 |
| AD-GPOREP-18, AD-GPOREP-19, AD-GPOREP-20 | AD-GPOREP-17 |

The Group Policy consolidation reduces these checks from 28 to 22. Retired GPO IDs no longer have standalone tests; the mappings above preserve their legacy-tag destinations.

## Retired computer test IDs

The computer and domain-computer checks were consolidated in the same way. Historical `-Tag` and `-ExcludeTag` selectors and the retired IDs redirect to the surviving checks.

| Retired ID | Consolidated into |
|---|---|
| AD-COMP-02 | AD-DCOMP-06 |
| AD-COMP-09, AD-DCOMP-02 | AD-DCOMP-01 |
| AD-COMP-10 | AD-DCOMP-03 |
| AD-DCOMP-05 | AD-DCOMP-04 |
| AD-DCOMP-09 | AD-DCOMP-08 |

`AD-GPOL-04` retains its no-enforced-links pass/fail rule with a default severity of **Low**. Review any configuration that deliberately overrides its earlier **Info** severity.

## Retired schema test IDs

| Retired ID | Consolidated into |
|---|---|
| AD-SCH-02 | AD-SCH-01 (schema creation-year inventory) |
| AD-SCH-04 | AD-SCH-03 (schema version and class inventory) |

Both inventories now report **Investigate**. Exact retired IDs work with `-TestId` and `-ExcludeTestId` (and the corresponding `Selection` config fields). Legacy `-Tag` and `-ExcludeTag` selectors still work. Review old exclusions: excluding a retired ID excludes the entire combined check, even if you include it by its current ID. AD-SCH-05 remains separate and reports Windows LAPS and legacy Microsoft LAPS schema status.

Use the surviving ID in `TestSettings` rows; the aliases above apply to selection only.

These three checks share a cached `Invoke-MtADQuery` against the schema naming context of the validated domain controller. The query requires LDAPS or StartTLS; the checks do not fall back to unencrypted LDAP. The legacy `Get-MtADDomainState -Categories Schema` collector is unchanged.

## Known Misleading Outcomes

The following behaviors can hide incomplete access. They are documented here so operators do not misinterpret empty or partial results as proof of a clean configuration.

### DACL tests (AD-DACL-*)

`Get-MtLdapDacl` delegates to `Invoke-MtLdapSearch` and returns an empty array when no entries match. An empty result is indistinguishable from insufficient access. Tests set `$testResult = $true` even when the array is empty, so a pass does not prove the DACL was fully read.

### GPO tests (AD-GPO-*, AD-GPOL-*, AD-GPOREP-*, AD-GPOS-*)

An empty GPO inventory is not, by itself, proof of a complete audit: it may be a legitimate empty result or reflect an unreadable or incomplete query. Interpret it with collection status and the specific test's result. Failed metadata, link, or report collection remains unavailable (`null`), rather than being treated as an empty successful collection. The collector also records directory and SYSVOL version details; a missing XML scan or failed SYSVOL/report collection is not evidence that the scanned policy is clean. LDAP access alone does not prove policy files were read.

### DNS tests (AD-DNS-*)

If `Invoke-MtADManagementCommand` fails, the DNS category collector throws. `Get-MtADDomainState` catches the failure and leaves DNS arrays empty. The helper then skips with `NotConnectedActiveDirectoryDNS`, which does not distinguish "server has no data" from "query could not retrieve data."

### Configuration tests (AD-CFG-*)

`Get-MtLdapConfigurationContainer` catches individual query errors. The state object survives with empty arrays or null properties even when subqueries did not return data.

### Transport and cache

WinRM HTTPS-to-HTTP Negotiate fallback (commit `ca74fc79`) means a successful management result may have used HTTP; it does not prove the HTTPS listener or certificate was validated. `Get-MtADGpoState` caches by resolved domain and may reuse state across DCs. The target-scoped `Get-MtADDomainState` cache includes resolved target identity. Do not assume all scoped collections share unscoped data.

**This documents current behavior, not a future enforcement model.** Tests do not consistently emit `LimitedPermissions` or `NotAuthorized` when access is insufficient. A pass, skip, empty collection, or null result must be interpreted with the specific test's known ambiguity in view.
