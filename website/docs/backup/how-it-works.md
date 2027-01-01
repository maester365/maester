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
| `source` | Where the type is read from. For Graph: the `apiVersion`, the `path`, whether it is a `singleton` (one object, such as a tenant setting) and any `select`, `expand`, `filter`, `headers`, `top` (the page size of a large list) or `cloudOnly` (how `-CloudUsersAndGroupsOnly` leaves out synced objects). |
| `key` | The property that identifies an object, usually `id`. Empty for a singleton. |
| `name` | The property shown to people, usually `displayName`. |
| `children` | Reads made for each object after the list read, such as the `assignments` of every Intune profile. Each child is stored on its parent under `property`. |
| `volatile` | Properties left out of change detection. See [Volatile properties](#volatile-properties). |
| `redact` | Properties whose values are replaced before anything is written. See [Redaction](#redaction). |
| `permissions` | The application read permissions the type needs. |
| `restore` | Hints for a future restore: a documentation link, the `create` and `update` calls, and `notes`. |
| `enabled` | Whether `Backup-MtTenant` reads the type today. |
| `tier` | `config` (backed up by every run) or `directory` (a large data set, such as users or groups, read only with `-All` or when `-Type` names it). |
| `category` | Directory tier only: the name `-Type` accepts for the type's large data set, such as `Users` or `Groups`. |

Child reads are batched across all the objects of a type, twenty to a request, and every read goes through Maester's
Graph transport, so a backup shares the session cache, paging and throttling retries with the rest of Maester. A child
with more than one page (a group with more than 999 members) is paged when it is read.

### The directory tier

The entries with `tier` set to `directory` are the large data sets: users, groups, service principals, app
registrations, devices and delegated permission grants. They are `enabled`, but `Backup-MtTenant` reads them only
with `-All` (`Invoke-Maester -Backup -BackupAll`) or when `-Type` names their `category` (`Users`, `Groups`,
`ServicePrincipals`, `Applications`, `Devices`, `PermissionGrants`) or their exact type; otherwise they are `skipped`.
The categories come from the catalogue entries, so a new directory-tier entry joins one by naming it, and `Config`
stands for every config-tier type. With `-CloudUsersAndGroupsOnly`, an entry with `source.cloudOnly` leaves out the
objects synced from on-premises AD: with `filter`, Graph applies it as an advanced query (`$count=true`,
`ConsistencyLevel: eventual`), so their children are never read (groups); with `property`, they are read and then
left out where that property is true (users, whose read Graph cannot filter because it expands the manager). They are
read in pages of up to 999 (`top`), keep to configuration with `select`, and store each relationship once, on the
side that owns it: a group's `members` and `owners` as sorted ids (`ids` children), never a user's `memberOf`. The
reverse views (memberOf, owned objects, transitive membership) are not read; they follow from the snapshot. A user's
manager and a device's registered owners come in the same read as the object, with `expand`. See
[Large data sets](./index.mdx#large-data-sets) for what each type holds and how long a run takes.

An entry with `source.delta` is read through a Graph delta query as well (`<path>/delta`), with the relationships in
`delta.select` added to its `$select`. Graph returns their ids inline (`members@delta`, `owners@delta`), so a child
with that name is taken from the delta query instead of one read per object: the members and owners of every group,
and the owners of every service principal and app registration. The delta query is read before the list; an object
the list has and the delta query did not return (created in between) gets its children read on its own. The objects
themselves are always stored as the list reads them, never from the delta query, which leaves out the properties that
were never set: a snapshot taken with delta queries compares with one taken without them and shows no change, but for
one exception: a group with a service principal member shows a `members` change, because the delta query returns that
member and v1.0 `GET /groups/{id}/members` does not (see [Large data sets](./index.mdx#large-data-sets)). With
`-CloudUsersAndGroupsOnly`, a full read of groups takes no members or owners from the delta query, which Graph cannot filter to
cloud-only groups: they are read for each group the filtered list returns, as without delta queries. An incremental
read applies the delta query's member and owner changes to the groups the previous snapshot holds.

An entry with `delta.incremental` (users and groups) can be read for what changed only. A full read keeps the delta
query's `@odata.deltaLink` in the manifest; users need no relationship from it, so their full read asks for the link
alone (`$deltatoken=latest`, one request) before reading the list, and so do groups with `-CloudUsersAndGroupsOnly`. The next run reads the changes from that link: an
object marked `@removed` is left out, every other object it names is read again by its id with the list's `$select`
and `$expand` (twenty to a batch), and a group's `members` and `owners` are the previous snapshot's ids with the
changes applied (a group new to the snapshot has them read on its own). Every object the delta query did not name
keeps its entry from the previous manifest once its file is found in the store; a missing file (a store copied in
part) makes the run read that type in full. A delta link stands for a point in time, so the link is always read before
the objects it covers, and a run keeps none when Maester's session cache already holds backup reads of the type, whose
responses could be older than the link. See [Incremental runs](./index.mdx#incremental-runs) for when a run reads a type in full instead.

For how the catalogue is built and how to add a type, see [The backup catalogue](./catalogue.md).

## The store

A store is a folder:

```text
maester-backup/
  maester-backup.json                          the store's format version, id and creation time
  objects/<first 2 hex>/<sha256>.json          one object, named by the SHA-256 of its bytes
  snapshots/<yyyyMMddTHHmmssZ>_<tenantId>.json one manifest per run
  locks/                                       <tenantId>.lock while a run writes
  audit/<tenantId>/                            the audit history (see Audit history), apart from the snapshots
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
- `skipped`: the type is not enabled, or not selected: left out by `-Type` or `-Service`, or a directory-tier type
  in a run that neither has `-All` nor names it with `-Type`

A snapshot is `complete` when every type is `complete`, `skipped` or `notLicensed`, and `partial` otherwise. Every
failure is a gap; none is silent. The manifest's `selection` says what the run selected:
`all` (`-All`), `type` (the `-Type` values as given), `service`, `categories` (the large data sets it read) and
`cloudUsersAndGroupsOnly`. A type read with `-CloudUsersAndGroupsOnly` has `scope: cloudOnly` on its record.

A type with a delta query has `delta` on its record, the state the next run continues from:

```json
"delta": {
  "read": "incremental",
  "link": "https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=…",
  "fingerprint": "<sha256 of how the type was read>",
  "baseline": "2026-12-20T02:00:00Z",
  "from": "20261225T020000Z_fa4efa4e-0000-4000-8000-000000000000",
  "changes": 12
}
```

`read` is `full` or `incremental`. For users and groups read `complete`, `link` is the delta link to read the next
changes from, `fingerprint` the SHA-256 of the query (API version, path, select, expand, delta relationships, children
and the cloud-only scope), so a run whose catalogue or options differ reads the type in full, and `baseline` the start
of the full read the chain of incremental runs began with. An incremental read adds `from`, the snapshot it continued,
and `changes`, how many objects the delta query named. A run uses the link of the newest snapshot that read the type,
only after checking that it is the type's delta query on the connected Graph endpoint with a single `$deltatoken`, and
sends that token to the endpoint it is connected to: the link is data, never an address to follow.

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

**The content of a script is not redacted.** A backup keeps the full text of Intune scripts, remediations and BIOS
configurations (Base64, as Graph returns it). If a script holds a password or a key, so does the backup: keep secrets out of
scripts, and protect the backup folder like the scripts themselves.

## How Compare works

`Compare-MtBackup` matches the objects of two snapshots by type and key.

- An object only in the newer snapshot is `Added`; one only in the older snapshot is `Removed`.
- An object in both whose content hashes are equal has not changed and is not reported.
- An object whose content hashes differ is `Changed`. Both files are read, and `Paths` lists every place where the
  values differ, as JSON paths such as `conditions.users.excludeUsers`, leaving out volatile properties.

Only the objects of a type that was read in both snapshots (`complete` or `partial` in each) are compared. Otherwise
the type is one `NotCompared` row with its two statuses in `Detail`, such as `complete → skipped`: a run without
the large data sets after one with them gives one such row for each directory-tier type, never each user as `Removed`.
A type read in a different scope in the two snapshots is not compared either: a run with `-CloudUsersAndGroupsOnly`
and one without give one row each for users and groups, with `Detail` such as
`complete (all) → complete (cloud only)`, never each synced user as `Removed`.
A type neither snapshot read, or one that failed the same way in both, gives no row.

Arrays are compared position by position: `conditions.users.includeUsers[2]` means the third entry differs. An entry
added at the front of a list moves every entry after it, so each later position is reported.

Compare works entirely from the store. It needs no connection, except to know which tenant you mean when you don't
name the snapshots.

## What is not backed up

- **Users, groups, service principals, app registrations and devices, unless you ask for them.** They are the
  directory tier, read only with `-All` or `-Type Users` and the like. Without them, a type that refers to them stores only their ids,
  such as the users a Conditional Access policy excludes. Even with it, a user's sign-in activity and other values that
  change on their own are not read, and the group PIM schedules (`enabled` false) are not read yet: Graph needs the
  PIM-enabled groups first.
- **Data**: mail, files, sites, chats and the like.
- **Secrets Graph never returns**, such as client secret values, certificate private keys and most passwords. A
  backup can't hold what the API does not give out, so a restore of such an object will need the secret again.
- **Redacted values**, as described above.
- **Content that older versions missed.** Maester 3.1.0 saved these without part of their content, and did not list
  it as a gap: the content of Intune scripts, remediations and BIOS configurations, the approver groups of Multi Admin
  Approval policies, the apps of app protection and app configuration policies, the messages of compliance notification
  templates, the groups of staged rollout policies, and the rules of cloud firewall and threat intelligence policies.
  Later versions save it. The first backup after you update shows each of these objects as changed once. Older
  snapshots can't be completed.
- **Types that are catalogued but not enabled yet**: most SharePoint settings, which wait for Maester's REST
  transport; the Exchange Online and Purview cmdlets that need a parameter or a role beyond a reader's, or that hold one
  object per mailbox or user; the Teams settings the configuration API does not serve; and a few Graph types that need a value from another read first (see each
  entry's `restore.notes`).

```powershell
Get-MtBackupCatalogue | Where-Object { -not $_.enabled } | Select-Object type, @{ n = 'kind'; e = { $_.source.kind } }
```
