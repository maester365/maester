---
title: Continue a stopped run or backup
description: Save each finished test or backup type with -CheckpointPath, and continue from the last one when Invoke-Maester or Backup-MtTenant was stopped.
since: '3.1'
sidebar:
  order: 6
---

# Continue a stopped run or backup

A run of every test, or a backup of a large tenant, can take a while. With `-CheckpointPath`, `Invoke-Maester` and
`Backup-MtTenant` save each finished step in a file. When the run stops part way, because you pressed Ctrl+C, the
computer restarted or a role expired, run the same command again and it continues from that file.

```powershell
Connect-Maester
Invoke-Maester -CheckpointPath ./maester-run.checkpoint
```

```powershell
Connect-Maester
Backup-MtTenant -All -CheckpointPath ./maester-backup.checkpoint
```

The file is deleted when the run is complete, so the same command then starts a new run.

## What is kept

**Tests.** A test that ended in Passed, Failed or Investigate keeps its result. These run again:

- Tests that ended in an error or were skipped.
- Tests with a request that got no answer or was refused, for example because the connection dropped or a role expired.
- Tests of a service that you are now connected to with another account, organization or domain.
- Teams and SharePoint tests when the MicrosoftTeams or PnP.PowerShell module is imported, because the modules do not
  say which account they use.
- Custom tests whose file or parameters changed, and [Pester-format tests](../writing-tests/pester-format-tests.md).

A [test family](../writing-tests/index.mdx) works out its tests again, and then keeps those that are finished.

The run ends with one set of reports that has every result. The JSON results get a `Continued` field with `StartedAt`,
when the run first started, and `ContinuedAt`, each time it was continued.

**Backups.** A type that was read in full, or that the tenant has no licence for, is kept. A type that failed, was
forbidden or was read in part is read again, and so is one whose service is now connected with another account. The
snapshot is written once every type is done, so a stopped backup never shows up as a snapshot. The manifest's `startedAt` is when the first type was read, and `continuedAt` lists each time
the backup was continued. The types in the snapshot were read between `startedAt` and `completedAt`.

## When a run starts from the beginning

Maester starts again, and says why, when:

- The run started more than 24 hours ago.
- The version of Maester, the tenant, or the account or app you are connected with is another one.
- The Maester config changed (runs), or the options of the backup changed (backups).
- The backup store has a newer snapshot of the tenant.

`Invoke-Maester` does not save its progress with `-RedactUserIdentity`.

:::caution[Keep the file private]
The file of a run holds test results, and the file of a backup lists the names of objects in your tenant. On macOS and
Linux, Maester makes it readable by your account only. If you do not continue a run, delete its file.
:::

`Invoke-Maester -Backup` saves the progress of the tests. To save the progress of a backup, run `Backup-MtTenant` on
its own.
