---
title: How Maester Backup works
description: The backup catalogue, the store's layout, canonical JSON and content hashes, volatile and redacted properties, how Compare-MtBackup finds changes, and what is not backed up.
since: '3.1'
sidebar:
  order: 2
---

# How Maester Backup works

Maester Backup has three parts: a **catalogue** that says what to read, a **collector** (`Backup-MtTenant`) that reads
it, and a **store**, a folder of JSON files that keeps every snapshot. This page explains each one, so you can trust
what is in your backups and read them without Maester if you ever need to.

## The catalogue

The catalogue has one entry for each configuration type, such as `entra/conditional-access-policy` or
`intune/device-configuration`. It holds facts only, no code: where the type is read from, how to tell its objects
apart, and what to leave out. `Get-MtBackupCatalogue` lists the entries; they ship with the module as
`assets/backup/catalogue/<service>/<name>.json`.

```powershell
Get-MtBackupCatalogue -Type 'entra/conditional-access-policy' | Format-List
```

The main fields of an entry:

| Field | What it says |
| --- | --- |
| `type` | `<service>/<name>`. Unique, and never reused for something else. |
| `source` | Where the type is read from. For Graph: the `apiVersion`, the `path`, whether it is a `singleton` (one object, such as a tenant setting) and any `select`, `expand`, `filter` or `headers`. |
| `key` | The property that identifies an object, usually `id`. Empty for a singleton. |
| `name` | The property shown to people, usually `displayName`. |
| `children` | Reads made for each object after the list read, such as the `assignments` of every Intune profile. Each child is stored on its parent under `property`. |
| `volatile` | Properties left out of change detection. See [Volatile properties](#volatile-properties). |
| `redact` | Properties whose values are replaced before anything is written. See [Redaction](#redaction). |
| `permissions` | The application read permissions the type needs. |
| `restore` | Hints for a future restore: a documentation link, the `create` and `update` calls, and `notes`. |
| `enabled` | Whether `Backup-MtTenant` reads the type today. |
| `tier` | `config` (backed up by default) or `directory` (opt-in, planned). |

Child reads are batched across all the objects of a type, twenty to a request, and every read goes through Maester's
Graph transport, so a backup shares the session cache, paging and throttling retries with the rest of Maester.

For how the catalogue is built and how to add a type, see [The backup catalogue](./catalogue.md).

## The store

A store is a folder:

```text
maester-backup/
  maester-backup.json                          the store's format version, id and creation time
  objects/<first 2 hex>/<sha256>.json          one object, named by the SHA-256 of its bytes
  snapshots/<yyyyMMddTHHmmssZ>_<tenantId>.json one manifest per run
  locks/                                       <tenantId>.lock while a run writes
```

One store can hold the snapshots of several tenants. A snapshot's id is the time the run started (UTC) and the
tenant id, such as `20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000`, so the file names sort by time.

### Objects

Each object file is an envelope: a small `$maester` header (the `type`, `apiVersion`, `source` path, `key`, `name`,
`contentHash` and the `volatile` properties) and the `object`, the API's own JSON with its children merged in.

```json
{
  "$maester": {
    "apiVersion": "beta",
    "contentHash": "…",
    "key": "fa4efa4e-…",
    "name": "Block legacy authentication",
    "source": "/identity/conditionalAccess/policies",
    "type": "entra/conditional-access-policy",
    "volatile": ["createdDateTime", "modifiedDateTime"]
  },
  "object": { "…": "the policy as Graph returns it" }
}
```

The file is named after the SHA-256 of its own bytes, and it is written once and never changed. An envelope holds no
time and no run id, so a policy that has not changed produces the same bytes, the same name, and no new file. A
snapshot of a tenant where little changed costs little more than its manifest.

To read an object, take its `Sha256` from `Get-MtBackup -SnapshotId <id>` and open
`objects/<first two characters>/<sha256>.json`.

### Manifests

The manifest of a snapshot lists every type of the run with its `status` and `count`, every object with its `key`,
`name`, `sha256` and `contentHash`, and every **gap**: something that could not be read, with the `type`, the `key`
of the object (or none), a `reason` and the `detail`.

A type's status is one of:

- `complete`: every object and every child read
- `partial`: the list was read, but a child read failed for some objects
- `failed`: the read failed
- `forbidden`: the connection lacks a permission
- `notLicensed`: the tenant has no licence for the feature
- `skipped`: the type is not enabled, or not selected with `-Type` or `-Service`

A snapshot is `complete` when every type is `complete`, `skipped` or `notLicensed`, and `partial` otherwise. Every
failure is a gap; none is silent.

The manifest is written last, to a temporary file that is then renamed into place. A snapshot exists only once its
manifest does, so a run that stops half-way leaves some new objects behind but never a half-written snapshot.

### The lock

While a run writes, it holds `locks/<tenantId>.lock`, so two runs for the same tenant can't write to one store at
once. A lock older than six hours is treated as left behind by a run that died, and the next run takes it over.

## Canonical JSON and content hashes

Every JSON file the store writes is **canonical**: UTF-8 without a byte order mark, LF line endings, 2-space indent,
a final newline, and object keys sorted at every level. Array order is kept, because it often means something (the
order of rules, for example), except for lists of ids from relationship children, which are sorted. Numbers are
kept exactly as the API wrote them.

So the same configuration always gives the same bytes, on any machine. Two hashes come from that:

- **`sha256`**, the hash of the whole envelope's bytes. It names the file.
- **`contentHash`**, the hash of the canonical `object` with its volatile properties removed. Two objects with the
  same content hash hold the same configuration, even if a timestamp moved.

## Volatile properties

Some properties change without anyone changing the configuration. `modifiedDateTime` moves when Microsoft touches
an object. A volatile property is stored like any other, but it is left out of the content hash and out of
`Compare-MtBackup`, so it never shows up as a change.

Every Graph type treats `createdDateTime`, `lastModifiedDateTime` and `modifiedDateTime` as volatile. A type can add
its own, by name or as a dotted path through nested objects. For example, a permanent PIM role assignment has no
start date, and Graph returns the time of the read in `scheduleInfo.startDateTime`. Without care, every snapshot
would report every permanent assignment as changed. So `entra/role-assignment-schedule` and
`entra/role-eligibility-schedule` list `scheduleInfo.startDateTime` as volatile.

## Redaction

A few configuration objects carry a secret that Graph returns, such as a Wi-Fi pre-shared key in an Intune device
configuration or a client secret in an API connector. The catalogue lists those properties in `redact`. Their values
are replaced with `[redacted]` wherever they appear in the object, before it is hashed or written, so the secret never
reaches the store.

One side effect: a change to a redacted value alone is not seen as a change.

## How Compare works

`Compare-MtBackup` matches the objects of two snapshots by type and key.

- An object only in the newer snapshot is `Added`; one only in the older snapshot is `Removed`.
- An object in both whose content hashes are equal has not changed and is not reported.
- An object whose content hashes differ is `Changed`. Both files are read, and `Paths` lists every place where the
  values differ, as JSON paths such as `conditions.users.excludeUsers`, leaving out volatile properties.

Arrays are compared position by position: `conditions.users.includeUsers[2]` means the third entry differs. An entry
added at the front of a list moves every entry after it, so each later position is reported.

Compare works entirely from the store. It needs no connection, except to know which tenant you mean when you don't
name the snapshots.

## What is not backed up

- **Users, groups, service principals and app registrations.** These are directory objects, not configuration. A
  type that refers to them stores their ids, such as the users a Conditional Access policy excludes. An opt-in
  **Directory tier** that backs them up, with relationships such as group members, is planned. Until then, the
  catalogue lists a few directory-tier types with `enabled` set to false.
- **Data**: mail, files, sites, chats and the like.
- **Secrets Graph never returns**, such as client secret values, certificate private keys and most passwords. A
  backup can't hold what the API does not give out, so a restore of such an object will need the secret again.
- **Redacted values**, as described above.
- **Types that are catalogued but not enabled yet**: Exchange Online, Purview, Teams and most SharePoint settings, which
  wait for Maester's REST transport, and a few Graph types that need a value from another read first (see each
  entry's `restore.notes`).

```powershell
Get-MtBackupCatalogue | Where-Object { -not $_.enabled } | Select-Object type, @{ n = 'kind'; e = { $_.source.kind } }
```
