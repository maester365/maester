---
title: Follow a run live
description: Get an event for each phase, test, request and message of an Invoke-Maester run as it happens, to show the run in your own app, dashboard or pipeline.
sidebar:
  order: 5
---

# Follow a run live

`Invoke-Maester -OnEvent` calls your script block with each event of the run as it happens: the phases, the
tests that will run, each test that starts and finishes, each request to a Microsoft service, and the warnings.
Use it to show a run in your own app, on a dashboard or in a pipeline. The results and the reports are the same
with and without it.

```powershell
Connect-Maester

Invoke-Maester -NonInteractive -OnEvent {
    param($e)
    $e | ConvertTo-Json -Depth 6 -Compress | Add-Content ./run-events.jsonl
}
```

This writes one JSON object per line. Another program can read the file while the run is going on.

This shows only the tests that fail, as they fail:

```powershell
Invoke-Maester -NonInteractive -OnEvent {
    param($e)
    if ($e.type -eq 'test.finished' -and $e.result -eq 'Failed') { Write-Host "$($e.id) failed ($($e.severity))" }
}
```

## The events

Every event has these fields:

| Field | Value |
| --- | --- |
| `v` | The version of the format, `1` |
| `seq` | The number of the event in the run, from 1, without gaps |
| `type` | The type of the event |
| `time` | When it was sent, in UTC, such as `2026-12-24T20:31:08.174Z` |

The types, in the order they come in a run:

| Type | Sent | Fields |
| --- | --- | --- |
| `run.started` | First | `maesterVersion`, `phases` (the names of the phases, in order), `dryRun` |
| `phase` | When a phase starts | `name`: `Prepare`, `Run tests`, `Results` or `Reports` |
| `tenant` | When the tenant and the services were read | `id`, `name`, `services` (each with `name`, `connected` and `detail`) |
| `plan` | Before the first test | `total`, `tests` and `decided` (see below) |
| `test.started` | When a test starts | `id` |
| `test.finished` | When a test finishes | `id`, `result`, `severity`, `seconds`, `reasonCode`, `reason` |
| `request` | After each request | See [Requests](#requests) |
| `output` | When a long-running test or a pack writes output | See [Output of a test](#output-of-a-test) |
| `log` | When Maester writes a message | `level` (`info`, `warning` or `error`), `message`, `testId` |
| `backup.started` and the other `backup.*` events | With `-Backup`, after the reports | See [Backup](#backup) |
| `run.finished` | Last | `completed`, `seconds`, and the counts `total`, `passed`, `failed`, `errors`, `investigate`, `skipped` and `notRun` |

`completed` is `false` when the run stopped early: an error, a setting that is not valid, or Ctrl+C.

In `plan`, `tests` lists the tests that will run, each with `id`, `title`, `product`, `area`, `severity`,
`userImpact`, `implementationCost` and `mitre` (the attack techniques). `decided` lists the tests that already have a result and will not start, for
example because their service is not connected, with `result`, `reasonCode` and `reason`. `saved` is `true` for a
test that keeps the result it got before the run was stopped ([Continue a stopped run](./continue-a-run.md)). Tests that your
selection leaves out are in neither.

A test family, such as the results of a pack, works out its tests before the plan is known. Its `output` and
`request` events come before `plan`, and `testId` is the ID of the family.

[Pester-format tests](../writing-tests/pester-format-tests.md) run through Pester. They have no `test.started`
and `test.finished` events and are not in the plan. The counts in `run.finished` include them.

### Requests

| Field | Value |
| --- | --- |
| `testId` | The test that sent it. Empty when Maester itself did. |
| `service` | `Graph`, `Azure`, `Exchange`, `GitHub` or `PowerPlatform` |
| `method` | The HTTP method, or `PS` for an Exchange cmdlet |
| `path` | The address without its host, or the name of the cmdlet |
| `status` | The HTTP status, when there is one |
| `ok` | `false` when the request failed |
| `ms` | How long it took, in milliseconds |
| `cached` | `true` when the answer came from the cache and nothing was sent |
| `retry` | Which retry it was, `0` for the first try |
| `batch` | How many requests a Graph batch held, `0` for a single request |

A request that a test sends without Maester's helpers, for example with a Teams cmdlet, has no event.

### Backup

`Invoke-Maester -Backup` takes a [Maester Backup](../backup/index.mdx) snapshot after the reports are written. Its
progress comes as these events, in this order, with a `request` event for each Graph read in between.
`Backup-MtTenant -OnEvent` gives a backup on its own the same events, from `backup.started` to `backup.finished`,
with no `run.*` events around them:

```powershell
Backup-MtTenant -OnEvent {
    param($e)
    if ($e.type -eq 'backup.type.finished') { Write-Host "$($e.backupType): $($e.objects) objects ($($e.status))" }
}
```

| Type | Sent | Fields |
| --- | --- | --- |
| `backup.started` | Once, when the store is locked and the snapshot id is chosen | `snapshotId`, `tenantId`, `path` (the store), `selection` (what was selected, such as `Config, Users`), `read` (`incremental` when users and groups are read for their changes where an earlier snapshot can be continued, `full` with `-Full` or when no selected type can be), `types` (how many types the snapshot will have), `saved` (how many of them are kept from a backup that was [stopped and continued](./continue-a-run.md); each still sends its `backup.type.started` and `backup.type.finished`) |
| `backup.type.started` | When a type starts | `backupType` (such as `entra/user`), `service`, `name` (its display name), `index` (from 1), `types`, `read` (`full` or `incremental`), `from` (the snapshot an incremental read continues from) |
| `backup.type.progress` | At most once a second while a type is read and written, and when its step changes | `backupType`, `phase` (`count`, `delta`, `changes`, `list`, `children`, `reread` or `write`), `fetched` (objects read so far from the pages of a list), `done` (objects written), `total`, `totalKind`, `name` (the object written last), and the changes so far: `added`, `changed`, `unchanged` |
| `backup.type.finished` | When a type is done | `backupType`, `status` (`complete`, `partial`, `failed`, `forbidden` or `notLicensed`), `read`, `objects`, `newFiles`, `compared`, `added`, `changed`, `removed`, `unchanged`, `gaps`, `seconds` |
| `backup.finished` | Last | `completed`, `seconds`, and for a completed backup `snapshotId`, `status`, `types`, `objects`, `newFiles`, `comparedTypes`, `added`, `changed`, `removed`, `unchanged` and `gaps` |

`total` is the number of objects when Graph could count them before the read (users, groups, service principals,
app registrations and devices, with one `$count` request) or once the read is done. For an incremental read
`totalKind` is `changes`: the total is the number of changes the delta query returned, not the objects of the
tenant. It is empty when nothing is known yet.

The changes compare each object with the last snapshot of the store that backed up its type, by its content hash
(which leaves out volatile properties such as `modifiedDateTime`, as `Compare-MtBackup` does). `compared` is `false`
when there is nothing to compare with: the first backup of the type, a snapshot that read it in another scope
(`-CloudUsersAndGroupsOnly`), or a read that failed. `removed` counts the objects that snapshot had and this one does
not, once the type is done.

### Output of a test

`output` events carry what a test writes with
[Write-MtTestOutput](../commands/Write-MtTestOutput.mdx) and
[Write-MtTestProgress](../commands/Write-MtTestProgress.mdx): `testId`, `kind`, and `text` or `progress`.

| `kind` | Value |
| --- | --- |
| `title` | `text` is the title of what follows |
| `text` | `text` is one or more lines of the log |
| `status` | `text` replaces the status line before it |
| `error` | `text` is an error the tool reported |
| `progress` | `progress` has the fields of `Write-MtTestProgress`: `stage`, `completed`, `total`, `items`, `results` and the others |

## What to know

- **Your script block runs on the thread of the run.** The run waits for it, so keep it short. Put the event in
  a queue or a file, and do the slow work somewhere else.
- **It can't break the run.** If it throws, the run goes on without events and warns you once at the end. What it
  returns is ignored.
- **The events can hold details of your tenant**, such as object IDs, names in error messages and the filters of
  requests. They never hold tokens, request headers or the bodies of requests and responses. Maester gives them
  to your script block only.
- **The format only grows.** New types and fields can be added, so ignore the ones you don't know. `v` changes
  only if something that exists has to change.
