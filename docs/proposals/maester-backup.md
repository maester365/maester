# Maester Backup: phase 1 contract

Status: in progress. This file is the contract between the parts of Maester Backup phase 1: the
catalogue, the engine and the commands. Change it first when a part needs a different shape.

Maester Backup keeps continuous, versioned copies of a tenant's **configuration** (not its data) as
JSON. There is never a wholesale restore: a restore is a small script, written by an AI or a person
against today's APIs, from a diff between a backup and the live tenant (phase 2).

Phase 1 ships: the catalogue for every Microsoft365DSC configuration resource, a collector that runs
the Graph entries, the local folder store, and `Backup-MtTenant`, `Get-MtBackup`, `Compare-MtBackup`.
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
  "tier": "config",                             // config (always on) | directory (opt-in, phase 2; enabled false)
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
  "enabled": true,                              // false: catalogued but not collected yet
  "m365dsc": ["AADConditionalAccessPolicy"],    // Microsoft365DSC resources it covers
  "learnedFrom": ["m365dsc"]                    // m365dsc | entraexporter | cipp | maester | zta (Zero Trust Assessment)
}
```

Rules:

- Relationships are stored once, on the owning side (a group's `members`, never a user's `memberOf`).
  Relationship children use `"ids": true`.
- Only API shapes (URLs, cmdlet names, permissions) are taken from other projects, never code.
- `enabled` is `false` for every `cmdlet` and `rest` entry in phase 1, and for every `directory`-tier entry.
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

`status` per type: `complete`, `partial` (some children failed), `failed`, `skipped` (not enabled or
not selected), `notLicensed`, `forbidden`. The snapshot `status` is `complete` when every selected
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

## 4. Commands (PowerShell)

`powershell/public/backup/` (new job group) and `powershell/internal/backup/`.

- `Backup-MtTenant [-Path <folder>] [-Type <type[]>] [-Service <service[]>] [-WhatIf]`: reads every
  enabled catalogue entry through `Invoke-MtGraphRequest` (session cache, batching, paging,
  throttling; children batched across all parents of a type), writes objects and the manifest,
  returns the snapshot summary. Default path: `./maester-backup`.
- `Get-MtBackup [-Path] [-TenantId] [-SnapshotId] [-Type]`: lists snapshots, or the objects of one.
- `Compare-MtBackup [-Path] [-From <snapshotId>] [-To <snapshotId>]`: changes between two snapshots
  (default: the last two for the connected tenant). Rows carry `Change`, `Type`, `Key`, `Name`,
  `Paths`, `Detail`, `FromStatus`, `ToStatus`, `From` and `To`; a type that was not compared is one
  `NotCompared` row with its two statuses in `Detail`.
- `Get-MtBackupObject [-Path] [-SnapshotId] [-Type] [-Key] [-Name] [-Raw]`: the stored objects of a snapshot
  (default: the latest of the connected tenant, or of the only tenant in the store). Rows carry `SnapshotId`, `Type`,
  `Key`, `Name`, `Sha256`, `ContentHash` and the parsed `Object` and `Metadata` (the envelope's `object` and
  `$maester`), or with `-Raw` the stored envelope text as `Json`. Takes rows of `Get-MtBackup -SnapshotId` and of
  `Compare-MtBackup` from the pipeline (a `Removed` row is read from its `From` snapshot, a `NotCompared` row is
  skipped).
- `Get-MtBackupCatalogue [-Service] [-Type]`: the catalogue entries.
- `Invoke-Maester -Backup [-BackupPath <folder>]`: opt-in (off by default). After the tests, runs `Backup-MtTenant
  -Path <BackupPath>` with the run's connection and session cache. A backup that fails writes a warning and does not
  fail the run. There is no `maester-config.json` setting for it yet.

Mock data: a Graph replay scenario `backup-basic` under `powershell/tests/fixtures/graph-replay`.
