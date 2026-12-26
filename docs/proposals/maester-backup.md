# Maester Backup: phase 1 contract

Status: in progress. This file is the contract between the parts of Maester Backup phase 1: the
catalogue, the engine and the commands. Change it first when a part needs a different shape.

Maester Backup keeps continuous, versioned copies of a tenant's **configuration** (not its data) as
JSON. There is never a wholesale restore: a restore is a small script, written by an AI or a person
against today's APIs, from a diff between a backup and the live tenant (phase 2).

Phase 1 ships: the catalogue for every Microsoft365DSC configuration resource, a collector that runs
the Graph entries, the local folder store, and `Backup-MtTenant`, `Get-MtBackup`, `Compare-MtBackup`. The directory
tier (section 5) adds the large data sets (users, groups and their members, service principals, apps, devices and
consent grants), read only when a run asks for them: `-All`, or `-Type` with their category (`Users`, `Groups`...).
Exchange Online, Security & Compliance, Teams and SharePoint entries are catalogued but not run: they
wait for the shared REST transport (no PowerShell module host), built separately.

## 1. Catalogue

One JSON file per resource type: `powershell/assets/backup/catalogue/<service>/<name>.json`, where
`<service>` is a service folder name from the repository layout rules (`entra`, `intune`, `exchange`,
`purview`, `teams`, `sharepoint`, `defender`, `power-platform`, ...) and `<name>` is the type name in
kebab-case. The schema is `powershell/assets/backup/catalogue.schema.json`.

```jsonc
{
  "type": "entra/conditional-access-policy",   // <service>/<name>, unique, never reused
  "displayName": "Conditional Access policy",
  "service": "entra",
  "tier": "config",                             // config (every run) | directory (a large data set: read only with
                                                //   -All or when -Type names it, section 5)
                                                // directory tier only: "category": "Users" (the -Type name of its
                                                //   large data set)
  "source": {
    "kind": "graph",                            // graph | cmdlet | rest
    "apiVersion": "beta",                       // graph: v1.0 | beta
    "path": "/identity/conditionalAccess/policies",
    "singleton": false,                         // true: the path returns one object, not a collection
    "select": null,                             // optional string[]
    "expand": null,                             // optional string[] (Graph allows one level)
    "filter": null,                             // optional OData filter
    "headers": null                             // optional object, e.g. { "ConsistencyLevel": "eventual" }: an advanced
                                                //   query, so the collector also sends $count=true
    // "top": 999                               // only when set: the page size ($top) of a large list
    // "keys": [...]                            // only when set: an API with no list operation; each key is read as
                                                //   path/{key} (copilot/policy-setting)
    // "ignoreErrors": ["404 NotFound"]         // only when set: errors of this read that mean nothing is configured
    // "notLicensedErrors": ["403 accessDenied"] // only when set: errors of this read that mean no licence for the
                                                //   feature, so the gap is notLicensed (Windows 365 answers 403
                                                //   accessDenied to a tenant with no licence, even with the permission)
  },
  // cmdlet source instead: { "kind": "cmdlet", "endpoint": "exchange" | "compliance" | "teams" |
  //   "sharepoint", "command": "Get-HostedContentFilterPolicy", "parameters": { } }
  "key": "id",                                  // property that identifies an object; "" for a singleton
  "name": "displayName",                        // property shown to people
  "children": [                                 // reads made for each object after the list read
    {
      "property": "assignments",                // stored on the object under this name
      "path": "/deviceManagement/deviceConfigurations/{id}/assignments",  // {id} = parent key
      "apiVersion": "beta",
      "select": null,
      "single": false,                          // true: the path returns one object
      "ids": false,                             // true: store only the sorted ids of the entries
      "ignoreErrors": []                        // error codes/messages that mean "not configured"
      // "top": 999                             // only when set: the page size of a large relationship (members)
    }
  ],
  "volatile": ["modifiedDateTime"],             // names or dotted paths left out of contentHash (still stored)
  "redact": [],                                 // property names whose values are replaced with "[redacted]"
  "references": [],                             // JSON paths whose values are directory object ids (phase 2)
  "permissions": ["Policy.Read.All"],           // application read permissions
  "restore": {                                  // hints for the restore kit (phase 2); facts, not code
    "docs": "https://learn.microsoft.com/graph/api/resources/conditionalaccesspolicy",
    "create": { "method": "POST", "path": "/identity/conditionalAccess/policies" },
    "update": { "method": "PATCH", "path": "/identity/conditionalAccess/policies/{id}" },
    "notes": ""
  },
  "enabled": true,                              // false: catalogued but not collected yet (directory tier: collected
                                                //   only with -All or when -Type names it)
  "m365dsc": ["AADConditionalAccessPolicy"],    // Microsoft365DSC resources it covers (directory tier: the Data
                                                //   resource it stands for, such as AADUser)
  "learnedFrom": ["m365dsc"]                    // m365dsc | entraexporter | cipp | maester | zta (Zero Trust Assessment)
}
```

Rules:

- Relationships are stored once, on the owning side (a group's `members`, never a user's `memberOf`).
  Relationship children use `"ids": true`.
- Only API shapes (URLs, cmdlet names, permissions) are taken from other projects, never code.
- `enabled` is `false` for every `cmdlet` and `rest` entry in phase 1. A `directory`-tier entry may be enabled; it
  is read only when the run asks for it, with -All or -Type (section 5), and has a `category`. The group PIM schedules stay disabled: Graph
  needs a groupId filter and answers 400 for a group that is not onboarded to PIM.
- No entry reads the reverse side of a relationship (memberOf, transitiveMemberOf, ownedObjects, registeredDevices,
  directReports, a principal's appRoleAssignments); it follows from the owning side in the same snapshot.
- A type that needs only some objects of a big list reads them with a filter and `$expand`, not a child read per
  object: `entra/application-federated-identity-credential` reads
  `/applications?$filter=federatedIdentityCredentials/$count ne 0&$expand=federatedIdentityCredentials` (an advanced
  query: `ConsistencyLevel: eventual` and `$count=true`), one paged read instead of every app registration and one
  more read per app.
- Two types may read one path with different filters (`entra/group-pim-policy` and `entra/role-management-policy` on
  `/policies/roleManagementPolicies`); the generator gives the second its own group key.

## 2. Store (local folder target)

```text
<root>/
  maester-backup.json                      { "formatVersion": "1.0.0", "repositoryId": "<guid>", "created": "<iso>" }
  objects/<first 2 hex>/<sha256>.json      one object envelope, addressed by the SHA-256 of its bytes
  snapshots/<yyyyMMddTHHmmssZ>_<tenantId>.json   one manifest per run
  locks/                                   a run holds locks/<tenantId>.lock while writing
```

Objects are written once and never changed, so an unchanged policy costs nothing in a new snapshot.
A snapshot is complete only once its manifest exists; the manifest is written last, to a temp file
renamed into place, and an existing manifest is never replaced.

A snapshot id names the UTC second its run started in. `Backup-MtTenant` chooses it after it takes
the tenant's lock: a run that finished earlier in the same second has written its manifest by then,
so when `store.SnapshotExists(id)` is true the run waits for the next second and takes that id
instead (it gives up after five tries). Two runs of one tenant therefore never share an id.

### Object envelope

```json
{
  "$maester": {
    "apiVersion": "beta",
    "contentHash": "<sha256 hex>",
    "key": "fa4efa4e-....",
    "name": "Block legacy authentication",
    "source": "/identity/conditionalAccess/policies",
    "type": "entra/conditional-access-policy",
    "volatile": ["createdDateTime", "modifiedDateTime"]
  },
  "object": { "...": "the API's own object, children merged under their property" }
}
```

No time or run id goes in an envelope (it would defeat de-duplication); those live in the manifest.
`volatile` records the names left out of `contentHash`, so two stored objects can be compared without
the catalogue that wrote them. `object` is Graph's JSON as Graph sent it (read with
`Invoke-MtGraphRequest -OutputType Json`): dates, numbers and strings are never reparsed.

### Canonical JSON

All JSON the store writes is canonical: UTF-8 without BOM, LF line endings, 2-space indent, a final
newline, object keys sorted by ordinal comparison at every level, array order kept except for
`"ids": true` children, which are sorted. Redacted values are replaced before hashing.
`contentHash` is the SHA-256 of the canonical JSON of `object` with the `volatile` properties removed:
names, or dotted paths through objects such as `scheduleInfo.startDateTime`. The object's file name is the SHA-256 of the whole envelope's bytes.

### Manifest

```json
{
  "formatVersion": "1.0.0",
  "snapshotId": "20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000",
  "tenantId": "fa4efa4e-0000-4000-8000-000000000000",
  "startedAt": "2026-12-26T01:45:00Z",
  "completedAt": "2026-12-26T01:46:10Z",
  "maesterVersion": "3.1.0",
  "status": "complete",
  "selection": { "all": false, "type": null, "service": null, "categories": [], "cloudUsersAndGroupsOnly": false },
  "types": [
    {
      "type": "entra/conditional-access-policy",
      "status": "complete",
      "count": 1,
      "objects": [ { "key": "fa4efa4e-....", "name": "Block legacy authentication", "sha256": "...", "contentHash": "..." } ]
    }
  ],
  "gaps": [ { "type": "intune/device-configuration", "key": null, "reason": "forbidden", "detail": "403 ..." } ]
}
```

`selection` says what the run selected: `all` (`-All`), `type` (the `-Type` values as given, or null), `service`
(`-Service`), `categories` (the large data sets it read, by category) and `cloudUsersAndGroupsOnly`. A manifest
without it (none was released) reads as the configuration only. A type record read with a narrower scope than every
object carries `scope` (`cloudOnly`: `-CloudUsersAndGroupsOnly` left out the objects synced from on-premises AD); a
comparison treats a type whose scope differs between the two snapshots as not compared (section 3). `status` per type: `complete`, `partial` (some children failed), `failed`, `skipped` (not enabled, not
selected, or a directory-tier type the run did not ask for), `notLicensed`, `forbidden`. The snapshot `status` is `complete` when every selected
type is `complete`, `skipped` or `notLicensed`, otherwise `partial`. Every failure is a `gap`, never
silent. Every catalogue entry that the run did not read is listed as `skipped`, with no objects, so
a manifest names every type of the catalogue it was written with.

A type is `partial` only after its list read succeeded: a child read failed for some objects (each
kept without that child), or an object had no value for its key property and was left out (it has
no key, so it cannot be matched in any snapshot). The list of keyed objects of a `partial` type is
therefore whole, and comparison treats it as it treats `complete`. A failed list read makes the
type `failed`, `forbidden` or `notLicensed`, with no objects.

A failed read is `notLicensed` when its message names a licence ("Request not applicable to target tenant",
`TenantNotLicensed` and similar), `forbidden` for any other 401 or 403, and `failed` otherwise. Some APIs answer a
tenant with no licence for the feature with an error that otherwise means a missing permission: Windows 365 answers
`403 accessDenied` even when the app has `CloudPC.Read.All`. Their entries opt in with `source.notLicensedErrors`
(`<status> <code>`, like `ignoreErrors`), which makes that error a `notLicensed` gap. The gap's detail keeps the error
and says to check the permission if the tenant has the licence, since a missing permission gives the same answer.
APIs that only a B2C tenant has (`entra/b2c-authentication-methods-policy`, `entra/identity-api-connector`,
`entra/authentication-events-flow`) answer another tenant with an `AADB2C` error, which their `ignoreErrors` read as
nothing configured.

## 3. Engine API (C#, `Maester.Engine.Backup`, in Maester.Engine.dll)

Pure, offline code: no network. PowerShell does the reads and passes JSON text in.

- `MtBackupJson.Canonicalize(string json, string[] sortedArrayPaths = null) : string`
- `MtBackupJson.ContentHash(string objectJson, string[] volatileProperties) : string`
- `MtBackupJson.Redact(string objectJson, string[] propertyNames) : string` (any depth)
- `MtBackupStore.Open(string root) : MtBackupStore` (creates the layout when missing)
- `store.AcquireLock(string tenantId) : IDisposable` (fails when another run holds it; stale after 6 h)
- `store.WriteObject(string type, string apiVersion, string source, string key, string name, string objectJson, string[] volatileProperties) : MtBackupObjectRef` (`Sha256`, `ContentHash`, `Key`, `Name`)
- `store.WriteManifest(string manifestJson) : string` (returns the path)
- `store.ListSnapshots(string tenantId = null) : MtBackupSnapshotInfo[]` (null or empty lists every
  tenant; PowerShell passes `$null` to a string parameter as `""`)
- `store.SnapshotExists(string snapshotId) : bool`
- `store.ReadManifest(string snapshotId) : string`, `store.ReadObject(string sha256) : string`
- `MtBackupDiff.Compare(MtBackupStore store, string fromSnapshotId, string toSnapshotId) : MtBackupChange[]`
  (`Type`, `Key`, `Name`, `Change` = Added | Removed | Changed | NotCompared, `Paths` = JSON paths of
  changed values, ignoring `volatile` ones, `FromStatus` and `ToStatus` = the type's status in each
  manifest, or `absent` when it does not list the type, and `Detail` = `"<from> → <to>"` for
  NotCompared)

  Only the objects of a type that is `complete` or `partial` in both snapshots are compared. Any
  other pair of statuses gives one `NotCompared` change for the type (empty `Key`, no `Paths`)
  instead of reporting each of its objects as Added or Removed: `entra/x: not compared (complete →
  forbidden)`. No change is given when neither snapshot read the type (`skipped` or `absent` on both
  sides) or its status is the same in both (`forbidden`, `failed` or `notLicensed` again), so the
  skipped entries every manifest lists and unchanged gaps add nothing to a comparison; each snapshot's
  `gaps` still lists them. An object whose child read failed in one snapshot is compared as stored, so it can
  show as Changed at that child's property; the manifest's gap for its key says why.

- `MtBackupHistory.GetHistory(MtBackupStore store, string tenantId, string type, string key, string upToSnapshotId = null) : MtBackupObjectHistory`
  (`Versions`, `UnreadSnapshotIds`, `Name`; null `tenantId` = the store's only tenant). A version
  (`MtBackupObjectVersion`) is a run of snapshots holding the object with the same `contentHash`: `Version`,
  `ContentHash`, `FirstSnapshotId`, `LastSnapshotId`, `SnapshotCount`, `SnapshotIds`, `FirstSha256`, `LastSha256`,
  `Change` (Added for the first version and after a removal, else Changed), `Paths` (what differs from the version
  before) and `RemovedInSnapshotId` (the first snapshot that read the type in full, in the same `scope`, without the
  object). A snapshot that did not read the type, or read it in another scope without the object, neither ends nor
  extends a version (`UnreadSnapshotIds`).
- `MtBackupHistory.Blame(MtBackupStore store, string tenantId, string type, string key, string atSnapshotId = null) : MtBackupBlameLine[]`,
  and `Blame(store, history)`: each line of the object's canonical JSON without its volatile properties (`LineNumber`,
  `Text`) with the `Version` and `SnapshotId` where it last changed, carried between versions by a linear-space Myers
  line diff. A version after a removal starts afresh. With `atSnapshotId`, blame is empty unless that snapshot holds
  the object.

The shared fixture `powershell/tests/fixtures/backup` (14 daily backups of a made-up tenant, with `expected.json`)
covers comparison, history and blame; tools that read a store test against the same file.

## 4. Commands (PowerShell)

`powershell/public/backup/` (new job group) and `powershell/internal/backup/`.

- `Backup-MtTenant [-Path <folder>] [-Type <type or category[]> | -All] [-Service <service[]>]
  [-CloudUsersAndGroupsOnly] [-WhatIf]`: reads the selected enabled catalogue entries through `Invoke-MtGraphRequest`
  (session cache, batching, paging, throttling; children batched across all parents of a type), writes objects and
  the manifest, returns the snapshot summary (with `Selection` and `CloudUsersAndGroupsOnly`). Default path:
  `./maester-backup`. With no options it reads the config tier; section 5 has the selection rules.
- `Get-MtBackup [-Path] [-TenantId] [-SnapshotId] [-Type]`: lists snapshots (with `Selection` and
  `CloudUsersAndGroupsOnly`), or the objects of one.
- `Compare-MtBackup [-Path] [-From <snapshotId>] [-To <snapshotId>]`: changes between two snapshots
  (default: the last two for the connected tenant). Rows carry `Change`, `Type`, `Key`, `Name`,
  `Paths`, `Detail`, `FromStatus`, `ToStatus`, `From` and `To`; a type that was not compared is one
  `NotCompared` row with its two statuses in `Detail` (and the two scopes when only the scope differs).
- `Get-MtBackupObject [-Path] [-SnapshotId] [-Type] [-Key] [-Name] [-Raw]`: the stored objects of a snapshot
  (default: the latest of the connected tenant, or of the only tenant in the store). Rows carry `SnapshotId`, `Type`,
  `Key`, `Name`, `Sha256`, `ContentHash` and the parsed `Object` and `Metadata` (the envelope's `object` and
  `$maester`), or with `-Raw` the stored envelope text as `Json`. Takes rows of `Get-MtBackup -SnapshotId` and of
  `Compare-MtBackup` from the pipeline (a `Removed` row is read from its `From` snapshot, a `NotCompared` row is
  skipped).
- `Get-MtBackupCatalogue [-Service] [-Type]`: the catalogue entries.
- `Invoke-Maester -Backup [-BackupPath <folder>]`: opt-in (off by default). After the tests, runs `Backup-MtTenant
  -Path <BackupPath>` with the run's connection and session cache. A backup that fails writes a warning and does not
  fail the run. `-BackupAll` passes `-All` (a warning without `-Backup`); finer selection is `Backup-MtTenant`'s own.
  There is no `maester-config.json` setting for it yet.

Mock data: a Graph replay scenario `backup-basic` under `powershell/tests/fixtures/graph-replay`, with a
directory-tier `entra/group` in the test catalogue whose members come in two pages.

## 5. Directory tier (large data sets)

Off by default. The parameter shape borrows its ideas from EntraExporter's `Export-Entra` (`-All`, `-Type` with
categories, `-CloudUsersAndGroupsOnly`); the code is Maester's own.

- `Backup-MtTenant` with no options reads the config tier only.
- `-All` reads every enabled entry, both tiers. `Invoke-Maester -Backup -BackupAll` passes it.
- `-Type` picks types and categories. A value with a `/` is a type pattern (`entra/conditional-access-policy`,
  `entra/*`); a value without one is a category, matched in any case: `Config` (every config-tier entry) or the
  `category` of a directory-tier entry. An unknown category is an error listing the valid ones. A directory-tier
  entry is read when `-Type` names its category or its exact type; a wildcard selects config-tier entries only, so
  `entra/*` never reads every user. `-Type Config, Users` is the configuration and the users; `-Type Users` alone is
  the users only.
- `-All` and `-Type` are separate parameter sets, so PowerShell refuses them together: `-All` is everything, and there
  is no "all but" form. `-Service` narrows either.
- The categories live on the catalogue entries (`category`, from the overrides' `Category`, required on a
  directory-tier entry and refused on a config-tier one), so a new entry, or a pack's, joins a category or adds one
  by naming it.
- `-CloudUsersAndGroupsOnly` leaves out the users and groups synced from on-premises AD. The entries say how, in
  `source.cloudOnly`: groups with `filter` (`onPremisesSyncEnabled ne true`, sent as an advanced query with
  `$count=true` and `ConsistencyLevel: eventual`), so a synced group's members and owners are never read; users with
  `property` (`onPremisesSyncEnabled`), left out after the read, because Graph answers `$filter=onPremisesSyncEnabled
  ne true` with `$expand=manager` with `400 Request_UnsupportedQuery` (checked on the demo tenant: the filter alone
  and `$count` work, with the expand every form of it fails). The user read is a page of 999 per request either way.
  The record of a type read this way has `scope: cloudOnly`, and the manifest's `selection.cloudUsersAndGroupsOnly` is
  true. Compare treats a type whose `scope` differs between the two snapshots as `NotCompared` (Detail
  `complete (all) → complete (cloud only)`); that check is in `Compare-MtBackupSnapshot`, after the engine's own,
  so the engine DLL did not change.
- `-WhatIf` lists each read with the option that adds it (`[added by -All]`, `[added by -Type Users]`) and what
  `-CloudUsersAndGroupsOnly` changes.

| Category | Type | Read | Children / expand |
| --- | --- | --- | --- |
| `Users` | `entra/user` | `GET v1.0/users?$select=<configuration properties>&$top=999` | `$expand=manager($select=id)` |
| `Groups` | `entra/group` | `GET v1.0/groups?$select=...&$top=999` | `members`, `owners`: `ids`, `$top=999` |
| `ServicePrincipals` | `entra/service-principal` | `GET v1.0/servicePrincipals?$top=999` (whole object) | `owners` (`ids`), `appRoleAssignedTo` |
| `Applications` | `entra/application` | `GET v1.0/applications?$top=999` (whole object) | `owners` (`ids`) |
| `Devices` | `entra/device` | `GET v1.0/devices?$select=...&$top=999` | `$expand=registeredOwners($select=id)` |
| `PermissionGrants` | `entra/oauth2-permission-grant` | `GET v1.0/oauth2PermissionGrants?$top=999` | none |

The group PIM schedules (disabled) are in `Groups` too.

Rules:

- Store each relationship once, on the owning side, and never fetch a reverse edge: a group's `members` and
  `owners` as sorted ids; an app role assignment on the resource service principal (`appRoleAssignedTo`), which covers
  assignments to users, groups and service principals with one read per service principal.
- Keep object ids; a name is resolved from the same snapshot.
- Configuration, not data: no mailbox, file or chat content. `$select` leaves out what changes on its own and is not
  configuration (`signInActivity`, `lastPasswordChangeDateTime`, `signInSessionsValidFromDateTime`,
  `onPremisesLastSyncDateTime`, `approximateLastSignInDateTime`); what changes on its own but means something is
  stored and marked `volatile` (a group's `renewedDateTime` and `expirationDateTime`, a device's OS version and
  compliance state, provisioning errors).
- Read-only permissions, included in `Get-MtGraphScope -Backup`: User.Read.All, Group.Read.All, Member.Read.Hidden,
  Application.Read.All, Device.Read.All, DelegatedPermissionGrant.Read.All.
- A run that does not ask for a directory-tier type lists it as `skipped` and records its selection, so a comparison
  with a run that has it gives one `NotCompared` row per type (section 3), never a `Removed` row per object.
- Not in this tier yet: org contacts (Exchange-managed; with the Exchange types), the group PIM schedules (need the
  PIM-onboarded groups), per-user authentication methods, directory role assignments outside PIM.

Scale, for 100,000 users and devices, 50,000 groups, 10,000 service principals, 5,000 apps: about 450 list pages;
100,000 member and owner reads of groups in 5,000 batch requests (plus the extra pages of groups over 999 members);
25,000 owner and assignment reads of service principals and apps in 1,250 batches. About 7,000 HTTP requests
(125,000 Graph reads), sent one after another. Measured on the demo tenant (98 groups, 879 service principals): about
2.5 s per batch of twenty child reads, so four to five hours at that size, nearly all of it group members and owners. The session cache holds the
responses until the run ends (about a gigabyte at this size); each type's parsed objects are released once they are
written.

Next: Graph delta queries (`/users/delta`, and `/groups/delta?$select=members,owners`, which returns the members
of every group in the same paged read instead of one read per group) so a run reads only what changed since the last
one, from a delta token kept with the store; sending batches in parallel; the group PIM schedules.
