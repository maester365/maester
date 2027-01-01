---
title: The backup catalogue
description: For contributors. How the Maester Backup catalogue is generated, how to add or change a type, where the API shapes come from, and what each field means.
since: '3.1'
sidebar:
  order: 3
---

# The backup catalogue

This page is for contributors. It explains how the catalogue that `Backup-MtTenant` reads is made, and how to add a
type or fix one. To use Maester Backup, start with the [overview](./index.mdx).

The catalogue is a folder of JSON files, one per type, at
`powershell/assets/backup/catalogue/<service>/<name>.json`, checked against
`powershell/assets/backup/catalogue.schema.json`. `<service>` is one of the service names from the
[repository layout](../contributing.md#repository-layout) (`entra`, `intune`, `exchange`, `purview`, ...).

## The catalogue is generated

**Never edit the JSON files by hand.** They are written by `build/backup/New-MtBackupCatalogue.ps1`, which deletes
the folder's JSON files and writes them all again on every run. A hand edit is lost the next time anyone runs it.

The script builds the catalogue from:

- **[Microsoft365DSC](https://github.com/microsoft/Microsoft365DSC)**: every resource whose `settings.json` has mode
  `Configuration` (resources with mode `Data`, such as users, groups, mailboxes and sites, are left out), the cmdlet it
  was generated from, its application read permissions, and `Utilities/cmdlet-mapping.json` for the Graph path and API
  version of each Graph cmdlet.
- **`build/backup/catalogue-overrides.psd1`**: the facts Microsoft365DSC does not hold.
- **This repository**: the Graph paths Maester's own checks already read, so their entries say so in `learnedFrom`.

Resources that read the same endpoint become one entry, because the backup stores the API's own object. For example,
the Intune resources that are subtypes of `/deviceManagement/deviceConfigurations` are one type,
`intune/device-configuration`. A resource that reads several endpoints becomes several entries.

## Add or change a type

1. Edit `build/backup/catalogue-overrides.psd1` (see [The overrides file](#the-overrides-file)).
2. Clone Microsoft365DSC and run the generator:

   ```powershell
   git clone https://github.com/microsoft/Microsoft365DSC /tmp/m365dsc
   ./build/backup/New-MtBackupCatalogue.ps1 -M365DscPath /tmp/m365dsc
   ```

   It prints how many entries it wrote, how many are enabled, and the count per service. It writes nothing, and says
   why, when a configuration resource has no source, two types get the same name, or an override names a resource or
   type that no longer exists.
3. Run the catalogue tests:

   ```powershell
   pwsh -NoProfile -Command "./powershell/tests/pester.ps1 -Include 'BackupCatalogue*'"
   ```

4. Look at the diff. A change to the overrides should change only the entries you meant to change. If other files
   change too, the Microsoft365DSC clone is probably newer than the one the catalogue was last made from; say so in
   the pull request.
5. Commit the overrides and the regenerated JSON together.

Some Graph lists leave out part of each object, or return it empty, with no error. To find the types that need
`ReadEach = $true`, connect to a test tenant that has objects of the type and run:

```powershell
./build/backup/Find-MtBackupMissingContent.ps1 -Verbose
```

It lists each property that Graph fills in only when the object is read by id. It can't find a relationship that Graph
never returns with the object, such as the apps of an app protection policy: that needs a child.

The backup commands are tested offline against the `backup-basic` Graph replay scenario. When a change affects how a
type is read (a new child, a filter, a redacted property), add the Graph responses that show it to that scenario under `powershell/tests/fixtures/graph-replay` (see
[Mock data and offline testing](../writing-tests/graph-fixtures.md)), with fake ids that start `fa4efa4e`.

## The overrides file

`catalogue-overrides.psd1` is a PowerShell data file. Its main sections:

| Section | What it holds |
| --- | --- |
| `ServicePrefixes` | The service folder of a Microsoft365DSC resource, by name prefix (`AAD` is `entra`, `Intune` is `intune`, ...). The first match wins. |
| `StemPrefixes`, `KebabWords`, `DisplayWords`, `DisplayPhrases` | How a resource name becomes a type name (`AADConditionalAccessPolicy` is `conditional-access-policy`) and a display name (`Conditional Access policy`). |
| `ResolutionOnlyPermissions` | Permissions Microsoft365DSC asks for only to turn ids into names. They are left out when another permission remains. |
| `Volatile` | Properties that are volatile for every entry of a source kind (`graph`, `cmdlet`, `rest`). |
| `SkipResources` | Configuration resources with nothing to back up, each with the reason. |
| `Resources` | Sources for Microsoft365DSC resources that its data does not map to one list endpoint: endpoints read with a raw request or a REST API, endpoints that need a parent id (as children), and merged types. |
| `EnabledCmdletTypes` | The cmdlet entries `Backup-MtTenant` reads over REST, by type name. Only these cmdlet entries are enabled. |
| `Types` | Facts for one type, by its group key: `graph:<path>`, `cmdlet:<endpoint>:<command>` or `rest:<endpoint>:<path>`, lowercase with no leading slash. Its name, key and name properties, children, extra volatile or redacted properties, restore hints and notes, and whether it is enabled. |
| `Extras` | Configuration endpoints Microsoft365DSC does not read at all, which CIPP, Maester's checks or the Zero Trust Assessment read, and the large data sets of the directory tier (`Tier = 'directory'`). An extra carries its own facts, and says where it was learned from (`Cipp`, `Maester`, `Zta`, `EntraExporter`, or `M365Dsc` with the Data resources it stands for). |
| `EntraExporterPaths`, `CippPaths` | Graph paths those projects read that match a catalogue path, so the entry records them in `learnedFrom`. |

For example, to make Graph's read time of a permanent assignment volatile, the `Types` entry of the role assignment
schedules adds a dotted path (its other keys left out here):

```powershell
'graph:rolemanagement/directory/roleassignmentschedules' = @{ Volatile = @('scheduleInfo.startDateTime'); ... }
```

And a configuration endpoint that Maester's checks read but Microsoft365DSC does not is an extra:

```powershell
@{ Kind = 'graph'; Maester = $true; Service = 'entra'; Path = '/identityProtection/settings/notifications'
   Name = 'identity-protection-notification-setting'; DisplayName = 'ID Protection notification settings'
   Singleton = $true; Permissions = @('IdentityNotifications.Read.All') }
```

Read the comments at the top of each section in the file before you add to it; they describe every key the
generator understands.

## Where shapes come from

The catalogue records **API shapes only**: URLs, cmdlet names, parameters and permissions. Never copy code from
another project into Maester, whatever its licence.

| `learnedFrom` | Project | What we take |
| --- | --- | --- |
| `m365dsc` | [Microsoft365DSC](https://github.com/microsoft/Microsoft365DSC) (MIT) | Configuration resources, their cmdlets, Graph paths and read permissions, from its data files. |
| `entraexporter` | [EntraExporter](https://github.com/microsoft/EntraExporter) (MIT) | The Graph paths it exports and the children it reads for an object. |
| `cipp` | [CIPP](https://github.com/CyberDrain/CIPP) (AGPL) | The Graph URLs of the tenant settings it reads. URLs only. |
| `maester` | Maester's own checks | The Graph paths our checks read with `Invoke-MtGraphRequest -RelativeUri`, found by the generator. |
| `zta` | [Zero Trust Assessment](https://github.com/microsoft/zerotrustassessment) | The configuration endpoints its checks read. |
| `learn` | Microsoft's API reference on [Microsoft Learn](https://learn.microsoft.com/rest/api/) | An endpoint no project reads, taken from its documentation (an `Extras` source with `Learn = $true`). |

Microsoft Graph's own documentation is the last word on a path, its permissions and how to write it back. Link to it
in a type's `restore.docs`, without a language in the URL (`https://learn.microsoft.com/graph/api/...`, not
`/en-us/`).

## Rules for a type

- **Large data sets go in the directory tier.** Users, groups, service principals, app registrations, devices and
  consent grants have `tier` set to `directory` (an `Extras` source with `Tier = 'directory'`). They are enabled, and
  `Backup-MtTenant` reads them only with `-All` or when `-Type` names their category or type. Give each a `Category`,
  the PascalCase name `-Type` accepts for its large data set (`Users`, `Groups`, `ServicePrincipals`, `Applications`,
  `Devices`, `PermissionGrants`; several entries may share one, `Config` is taken by the config tier, and the generator
  refuses a directory-tier type without one or a config-tier type with one). A new category is accepted by `-Type` as
  soon as an entry names it. Give a type whose objects can be synced from on-premises AD a `CloudOnly` for
  `-CloudUsersAndGroupsOnly`: `@{ filter = 'onPremisesSyncEnabled ne true' }` when Graph can filter the read (sent as an
  advanced query), or `@{ property = 'onPremisesSyncEnabled' }`, with the property in `Select`, when it cannot (Graph
  rejects that filter with `$expand=manager`). Give them `Top = 999` (the page size, on the source and on
  a relationship child) and a `Select` that keeps them to configuration, and name the Microsoft365DSC Data resource they
  stand for with `M365Dsc` (`AADUser`). Leave out values that change on their own, such as sign-in activity; mark
  volatile those that change on their own but still mean something.
- **Relationships are stored once, on the owning side.** A group's `members`, never a user's `memberOf`, and an app
  role assignment on the service principal that grants it (`appRoleAssignedTo`). A relationship child sets `ids` so
  only the sorted ids are stored. No entry reads a reverse view (memberOf, ownedObjects, transitive membership); the
  catalogue tests refuse one.
- **Read only what you need, in as few requests as you can.** A type that needs only some objects of a big list reads
  them with a `filter` and `expand`, not a child read per object. For example,
  `entra/application-federated-identity-credential` reads only the applications that have a federated credential, with
  the credentials expanded: one paged read instead of every app registration plus one more read per app. A relationship
  that Graph's delta query returns inline (a group's `members` and `owners`, the `owners` of an app or service
  principal) is read from it: `Delta = @{ Select = @('members', 'owners') }` adds them to the delta query's `$select`,
  and the `Ids` children of those names come from it instead of one read per object (keep the children: they are read
  per object for an object the delta query missed). Add `Incremental = $true` only for an entry with a `Select` that
  the delta query can track in full (users and groups); a delta query without `$select` tracks only some properties of
  a service principal or app. For a type with both a `CloudOnly` filter and incremental reads, give `CloudOnly` the
  `property` too, which is checked on the objects an incremental run reads again by id.
- **Secrets are redacted.** If Graph returns a secret in a property, add the property to the type's `redact` list.
- **Volatile is for values nobody set.** Timestamps and values the API generates on each read. Never mark a setting
  volatile to hide a change.
- **A type name is never reused.** Rename only when the old name was wrong, and say so in the pull request.
- **A cmdlet entry is enabled only after it was read on a tenant.** Name it in `EnabledCmdletTypes` in the overrides
  file once its cmdlet answered over REST (Exchange Online and Security & Compliance through the admin API, Teams
  through the configuration API, whose answer must match the MicrosoftTeams module's; add the Teams cmdlet to
  `Get-MtTeamsConfigurationType` too; SharePoint through the SharePoint admin REST API, once `Get-MtSpoRestPath` names
  the cmdlet's REST path). Leave out a cmdlet that needs a parameter to list anything, or that returns one object per
  mailbox or user. Other REST entries stay disabled until the shared REST transport can run them. The schema and
  `BackupCatalogue.Tests.ps1` enforce it.

## The fields of an entry

| Field | Meaning |
| --- | --- |
| `type` | `<service>/<name>` in kebab-case. Unique; the file is `catalogue/<service>/<name>.json`. |
| `displayName` | The name shown to people. |
| `service` | A service folder name from the repository layout. |
| `tier` | `config` (read by every run) or `directory` (a large data set, read only with `Backup-MtTenant -All` or when `-Type` names it). |
| `category` | Directory tier only, and required there: the large data set the type belongs to, the name `Backup-MtTenant -Type` accepts (`Users`, `Groups`...). |
| `source` | Where the type is read from. `kind` is `graph`, `cmdlet` or `rest`. Graph: `apiVersion` (`v1.0` or `beta`), `path` (no query string), `singleton`, `select`, `expand`, `filter`, `headers` (`ConsistencyLevel: eventual` makes the read an advanced query, sent with `$count=true`), and only where an entry needs them `keys` (an API with no list operation: each key is read as `path/{key}`) and `ignoreErrors` (errors of the read that mean nothing is configured, so the type is stored empty rather than as a gap; `404 NotFound` matches only that status with that Graph error code) and `notLicensedErrors` (errors of the read that mean the tenant has no licence for the feature, so the gap is `notLicensed` rather than `forbidden`; Windows 365 answers `403 accessDenied` to a tenant with no Windows 365 licence even when the app has `CloudPC.Read.All`, and a missing permission gives the same answer, so the gap's detail says to check it) and `readEach` (`true` for an API whose list leaves out part of each object: each object the list returns is read again as `path/{key}`, with `select` and `expand`, and stored as that read returns it; a lifecycle workflow's `tasks` and `executionConditions` come only from that read) and `top` (the page size of a large list, up to 999) and `cloudOnly` (how `-CloudUsersAndGroupsOnly` leaves out the objects synced from on-premises AD: `filter`, a `$filter` Graph applies as an advanced query, or `property`, a boolean property read with the object, the objects where it is true left out; an entry with both filters its list and checks the property on the objects an incremental run reads again by id) and `delta` (a Graph delta query on `path/delta`: `select`, the relationships it adds to `$select`, such as `members` and `owners`, whose ids Graph returns inline, so the `ids` children of those names are read from it instead of once per object; `incremental: true`, a run can read only what changed since the last snapshot, from the delta link its manifest keeps, which needs `select` on the source so the delta query tracks every property the list reads). Cmdlet: `endpoint` (`exchange`, `compliance`, `teams`, `sharepoint`, `places`), `command`, `singleton`, `parameters`, and where an entry needs it `ignoreErrors` (as for Graph: errors of the cmdlet that mean nothing is configured). REST: `endpoint` (`azureResourceManager`, `fabric` and `powerPlatform` are read; the others are catalogued only), `path` (`{tenantId}` is the tenant being backed up; `{scope}` is each Azure scope), `singleton`, `query`, and where an entry needs them `method` (`POST` for an API that lists with a POST, such as the Power Platform tenant settings), `list` (the property that holds the rows, when it is not `value`: Fabric lists tenant settings under `tenantSettings`), `scope` (the Azure scopes `{scope}` stands for: `managementGroup`, `subscription` or both; an object seen at two scopes is stored once) and `ignoreErrors` (as for Graph). The key and the name may be dotted paths (`properties.displayName`). |
| `key` | The property that identifies an object; empty for a singleton. |
| `name` | The property shown to people; empty for a singleton. |
| `children` | Reads made for each object: `property` (where the result is stored), `path` (with `{id}` for the parent's key), `apiVersion`, `select`, `expand`, `single` (the path returns one object), `ids` (store only the sorted ids), `top` (the page size, for a large relationship such as a group's members) and `ignoreErrors` (error codes or messages that mean "not configured" rather than a gap; `<status> <code>` matches only both). |
| `volatile` | Properties left out of the content hash and of compare: names, or dotted paths through objects. |
| `redact` | Property names whose values are replaced with `[redacted]`, at any depth, before anything is written. |
| `references` | JSON paths whose values are directory object ids, for the planned restore. |
| `permissions` | The application read permissions the type needs. |
| `restore` | Facts for the planned restore, not code: `docs` (a link), `create` and `update` (`method` and `path`, or null) and `notes`. |
| `enabled` | true when `Backup-MtTenant` reads the type (a directory-tier type only with `-All` or when `-Type` names it). |
| `m365dsc` | The Microsoft365DSC resources the entry covers: Configuration resources, and for a directory-tier type the Data resource it stands for (`AADUser`). |
| `learnedFrom` | Where its shape came from: `m365dsc`, `entraexporter`, `cipp`, `maester`, `zta`, `learn`. |
