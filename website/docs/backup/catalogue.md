---
title: The backup catalogue
description: For contributors. How the Maester Backup catalogue is generated, how to add or change a type, where the API shapes come from, and what each field means.
since: '3.1'
sidebar:
  order: 3
---

# The backup catalogue

This page is for contributors. It explains how the catalogue that `Backup-MtTenant` reads is made, and how to add a
type or fix one. To use Maester Backup, start with the [overview](./index.md).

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
| `Types` | Facts for one type, by its group key: `graph:<path>`, `cmdlet:<endpoint>:<command>` or `rest:<endpoint>:<path>`, lowercase with no leading slash. Its name, key and name properties, children, extra volatile or redacted properties, restore hints and notes, and whether it is enabled. |
| `Extras` | Configuration endpoints Microsoft365DSC does not read at all, which CIPP, Maester's checks or the Zero Trust Assessment read. An extra carries its own facts, and says where it was learned from (`Cipp`, `Maester` or `Zta`). |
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

Microsoft Graph's own documentation is the last word on a path, its permissions and how to write it back. Link to it
in a type's `restore.docs`, without a language in the URL (`https://learn.microsoft.com/graph/api/...`, not
`/en-us/`).

## Rules for a type

- **Configuration, not directory objects.** Users, groups, service principals and app registrations belong to the
  planned Directory tier. A directory-tier type has `tier` set to `directory` and `enabled` set to false; the
  generator refuses to enable one.
- **Relationships are stored once, on the owning side.** A group's `members`, never a user's `memberOf`.
  A relationship child sets `ids` so only the sorted ids are stored.
- **Read only what you need, in as few requests as you can.** A type that needs only some objects of a big list reads
  them with a `filter` and `expand`, not a child read per object. For example,
  `entra/application-federated-identity-credential` reads only the applications that have a federated credential, with
  the credentials expanded: one paged read instead of every app registration plus one more read per app.
- **Secrets are redacted.** If Graph returns a secret in a property, add the property to the type's `redact` list.
- **Volatile is for values nobody set.** Timestamps and values the API generates on each read. Never mark a setting
  volatile to hide a change.
- **A type name is never reused.** Rename only when the old name was wrong, and say so in the pull request.
- **Cmdlet and REST entries stay disabled** until the shared REST transport can run them. The schema enforces it.

## The fields of an entry

| Field | Meaning |
| --- | --- |
| `type` | `<service>/<name>` in kebab-case. Unique; the file is `catalogue/<service>/<name>.json`. |
| `displayName` | The name shown to people. |
| `service` | A service folder name from the repository layout. |
| `tier` | `config` (read by default) or `directory` (opt-in, planned; always disabled in phase 1). |
| `source` | Where the type is read from. `kind` is `graph`, `cmdlet` or `rest`. Graph: `apiVersion` (`v1.0` or `beta`), `path` (no query string), `singleton`, `select`, `expand`, `filter`, `headers` (`ConsistencyLevel: eventual` makes the read an advanced query, sent with `$count=true`), and only where an entry needs them `keys` (an API with no list operation: each key is read as `path/{key}`) and `ignoreErrors` (errors of the read that mean nothing is configured, so the type is stored empty rather than as a gap; `404 NotFound` matches only that status with that Graph error code) and `notLicensedErrors` (errors of the read that mean the tenant has no licence for the feature, so the gap is `notLicensed` rather than `forbidden`; Windows 365 answers `403 accessDenied` to a tenant with no Windows 365 licence even when the app has `CloudPC.Read.All`, and a missing permission gives the same answer, so the gap's detail says to check it). Cmdlet: `endpoint` (`exchange`, `compliance`, `teams`, `sharepoint`, `places`), `command`, `singleton`, `parameters`. REST: `endpoint`, `path`, `singleton`, `query`. |
| `key` | The property that identifies an object; empty for a singleton. |
| `name` | The property shown to people; empty for a singleton. |
| `children` | Reads made for each object: `property` (where the result is stored), `path` (with `{id}` for the parent's key), `apiVersion`, `select`, `expand`, `single` (the path returns one object), `ids` (store only the sorted ids) and `ignoreErrors` (error codes or messages that mean "not configured" rather than a gap; `<status> <code>` matches only both). |
| `volatile` | Properties left out of the content hash and of compare: names, or dotted paths through objects. |
| `redact` | Property names whose values are replaced with `[redacted]`, at any depth, before anything is written. |
| `references` | JSON paths whose values are directory object ids, for the planned restore. |
| `permissions` | The application read permissions the type needs. |
| `restore` | Facts for the planned restore, not code: `docs` (a link), `create` and `update` (`method` and `path`, or null) and `notes`. |
| `enabled` | true when `Backup-MtTenant` reads the type. |
| `m365dsc` | The Microsoft365DSC resources the entry covers. |
| `learnedFrom` | Where its shape came from: `m365dsc`, `entraexporter`, `cipp`, `maester`, `zta`. |
