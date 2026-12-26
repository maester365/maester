---
title: Maester Backup
description: Keep continuous, versioned backups of your Microsoft 365 tenant's configuration as plain JSON, and see what changed between two runs.
since: '3.1'
sidebar:
  label: Overview
  order: 1
---

# Maester Backup

Maester tells you whether your tenant is configured well today. Maester Backup remembers how it was configured
yesterday, last week and last month.

Every run of `Backup-MtTenant` reads your tenant's configuration (Conditional Access policies, authentication
methods, Intune profiles, Global Secure Access rules and much more) and writes it to a folder as plain JSON. Each run
is a **snapshot**. Snapshots are cheap: an object that has not changed since the last run is not stored again. When
something breaks, or someone changes a policy they should not have, you can see exactly what changed and when.

:::note[Preview]
Maester Backup is new and only in the [preview](../preview.md). The commands and the store format may still change
before it reaches a stable release.
:::

## What it is, and what it isn't

- **Configuration, not data.** Maester Backup keeps the settings and policies of your tenant. It does not back up
  mail, files, chats, users or groups.
- **Plain JSON in a folder you own.** Each object is the API's own JSON, with keys sorted so that the same
  configuration always gives the same file. You can read it, search it, diff it and keep it in git.
- **Versioned.** Every snapshot is kept. Compare any two of them.
- **No wholesale restore.** Maester will never push a whole snapshot back over your tenant. A tenant changes
  between a backup and the day you need it, and replaying everything would undo good changes along with the bad.
  Restores will be small and targeted instead: you pick what to put back, and a short script, written with AI help
  against today's APIs and reviewed by you, makes only that change. That is phase 2 (see [What's next](#whats-next)).

## What it covers today

The [backup catalogue](./how-it-works.md#the-catalogue) lists every configuration type Maester Backup knows. It
started from every configuration resource in [Microsoft365DSC](https://github.com/microsoft/Microsoft365DSC) and adds
what Maester's own checks and the [Zero Trust Assessment](../packs/zero-trust-assessment.md) read.

Today `Backup-MtTenant` reads the types that come from Microsoft Graph:

- **Entra ID**: Conditional Access, named locations, authentication methods and strengths, cross-tenant access,
  PIM role settings and schedules, entitlement management and lifecycle workflows, app consent policies, domains and
  more
- **Intune**: device configurations and their assignments, compliance policies, settings catalog, app protection,
  enrolment, scripts, roles and more
- **Global Secure Access**: forwarding profiles, filtering policies and rules, remote networks and Private Access
- **Copilot** settings and policies
- **Defender**: custom detection rules and attack simulation automations
- **Microsoft 365 admin settings** read through Graph (Forms, To Do, people settings, report settings and others), the
  SharePoint tenant settings Graph exposes, Places and Exchange role definitions

The Exchange Online, Purview (Security & Compliance), Teams and most SharePoint types are already in the catalogue,
but they are not read yet. They need Maester's REST transport, which reads these services without loading their
PowerShell modules. They will be switched on when it ships.

To see exactly what your version reads:

```powershell
Get-MtBackupCatalogue | Where-Object enabled | Select-Object type, displayName
```

## Quick start

```powershell
Install-Module Maester -AllowPrerelease -Force
Connect-Maester

# Take a snapshot
Backup-MtTenant -Path ./maester-backup

# Later, take another one
Backup-MtTenant -Path ./maester-backup

# List the snapshots in the store
Get-MtBackup -Path ./maester-backup

# See what changed between the last two snapshots of the connected tenant
Compare-MtBackup -Path ./maester-backup
```

`-Path` defaults to `./maester-backup` for every backup command, so you can leave it out when you work from the same
folder.

`Backup-MtTenant` returns a summary of the run: `SnapshotId`, `TenantId`, `Path`, `ManifestPath`, `Status`
(`complete` or `partial`), `Types` (how many types were read), `Objects` and `Gaps`.

Narrow a run with `-Service` or `-Type` (both take wildcards), and use `-WhatIf` to see the Graph reads it would make
without reading or writing anything:

```powershell
Backup-MtTenant -Service entra
Backup-MtTenant -Type 'entra/conditional-access-policy', 'entra/named-location' -WhatIf
```

`Get-MtBackup` lists one row per snapshot. Name a snapshot with `-SnapshotId` (or filter with `-Type`) to list its
objects, each with its `Type`, `Key`, `Name`, `Sha256` (the file it is stored in) and `ContentHash`. Two snapshots
that hold an object with the same content hash hold the same configuration.

```powershell
Get-MtBackup -Type 'entra/conditional-access-policy'
```

`Get-MtBackupObject` reads the objects themselves. Each row has the object's `Type`, `Key`, `Name`, `Sha256` and
`ContentHash`, the `Object` (the API's own JSON with its children merged in, parsed) and the envelope's `Metadata`.
Without `-SnapshotId` it reads the latest snapshot of the connected tenant (or, when not connected, of the only tenant
in the store). Filter with `-Type` and `-Name` (both take wildcards) and `-Key`, and add `-Raw` for the stored JSON
text (`Json`) instead of objects:

```powershell
Get-MtBackupObject -Type 'entra/conditional-access-policy' | Select-Object Name, @{ n = 'State'; e = { $_.Object.state } }
(Get-MtBackupObject -Type 'entra/named-location' -Name 'Contoso offices' -Raw).Json
```

Rows of `Compare-MtBackup` can be piped in: each changed or added object is read from the newer snapshot, and a
removed one from the older snapshot, as it was before it was removed:

```powershell
Compare-MtBackup | Where-Object Change -eq 'Changed' | Get-MtBackupObject
```

`Compare-MtBackup` returns one row per object that was `Added`, `Removed` or `Changed`, with the JSON `Paths` of the
values that changed:

```powershell
Compare-MtBackup | Format-Table Change, Type, Name, Paths
Compare-MtBackup -From '20261220T014500Z_<tenant id>' -To '20261226T014500Z_<tenant id>'
```

With `-To` alone it compares that snapshot with the one before it. With `-From` alone it compares that snapshot with
the latest one.

## Permissions

`Backup-MtTenant` only reads. It needs a Microsoft Graph connection with the read permissions of the types it backs
up. Each catalogue entry lists its own in `permissions`. To see every permission the enabled types use:

```powershell
Get-MtBackupCatalogue | Where-Object enabled | ForEach-Object permissions | Sort-Object -Unique
```

Or for one service:

```powershell
Get-MtBackupCatalogue -Service intune | Where-Object enabled | Select-Object type, permissions
```

The permissions Maester asks for by default cover many of these types, but not all of them. To sign in with all of
them, add `-Backup`. It is opt-in: without it, `Connect-Maester` asks for the same scopes as before.

```powershell
Connect-Maester -Backup

# The same, with Connect-MgGraph
Connect-MgGraph -Scopes (Get-MtGraphScope -Backup)
```

`-Backup` adds the permissions of every enabled Microsoft Graph type of the catalogue, read from the catalogue itself,
so it follows the catalogue when types are added. It adds only read permissions (`*.Read`, `*.Read.*` or
`*.ReadBasic.*`), never a `ReadWrite` one. Each of them needs admin consent once in the tenant, like Maester's other
scopes.

For a pipeline, give the Maester app the same permissions when you create it, or add them to an app you already have:

```powershell
New-MtMaesterApp -Name 'Maester Backup' -Backup
Update-MtMaesterApp -AppId '<application id>' -Backup
```

An app signs in without a user, so it gets the application form of each permission. Microsoft Graph offers
**CopilotSettings-LimitedMode.Read** (the `copilot/limited-mode` type) and **CopilotPolicySettings.Read** (the
`copilot/policy-setting` type) only as delegated permissions: the app skips them with a warning, and those types stay
`forbidden` gaps when the backup runs as the app. Back them up with a delegated sign-in.

You don't need every permission to start. A type the connection cannot read becomes a **gap** in the snapshot, not a failure: the run
carries on and backs up everything else. Gaps are reported with a reason: `forbidden` (a permission is missing),
`notLicensed` (the tenant has no licence for the feature) or `failed` (the read failed for another reason).

```powershell
$snapshot = Backup-MtTenant
$snapshot.Gaps | Format-Table type, key, reason, detail
```

Add the permissions for the gaps you care about to your Maester app, run again, and they fill in. A licence gap does
not make a snapshot `partial`; a missing permission or a failed read does.

## Run it on a schedule

A backup is most useful when it runs every day without anyone thinking about it. If you already
[monitor your tenant with Maester](../monitoring/readme.mdx) in a pipeline, add `-Backup` to `Invoke-Maester`. After
the tests, it takes a snapshot with the same connection and session cache:

```powershell
Invoke-Maester -Backup -BackupPath ./maester-backup
```

`-Backup` is off by default. `-BackupPath` defaults to `./maester-backup`. A backup that fails writes a warning and
does not fail the test run. To control the backup yourself (`-Type`, `-Service`, or its summary), run
`Backup-MtTenant` after `Invoke-Maester` in the same script instead:

```powershell
Backup-MtTenant -Path ./maester-backup
```

The pipeline guides show where that script is:

- [GitHub Actions](../monitoring/github.mdx)
- [Azure DevOps](../monitoring/azure-devops.mdx)
- [Azure Automation](../monitoring/azure-automation.mdx)

The store is a folder, and hosted runners and Automation sandboxes are thrown away after each run. Keep the folder
somewhere that lasts, and bring it back before the next run, so each snapshot is added to the same store:

- **In a private git repository.** Objects are written once and never change, and every file is canonical JSON, so the
  store works well in git: each commit adds the new snapshot's manifest and only the objects that changed. In a
  pipeline, commit and push the folder after the backup (the pipeline's identity needs write access to the
  repository).
- **In storage.** Copy the folder to and from an Azure Storage account or a file share.

A backup holds the details of your security configuration. Keep it as private as you keep the tenant's admin
centres: a private repository or storage account that only your admins can read.

Only one run at a time can write a tenant's snapshot to a store. A second run for the same tenant stops with an error
while the first holds the lock.

## Status

Maester Backup is in **preview**. Phase 1 covers backup and compare for the Graph-based types. Feedback is very
welcome on [GitHub](https://github.com/maester365/maester/issues) or [Discord](https://discord.maester.dev).

## What's next

These are planned. They are not in Maester yet:

- **Exchange Online, Purview, Teams and SharePoint**, through the REST transport.
- **The Directory tier**: an opt-in backup of users, groups and service principals, and the relationships between
  them, such as group members.
- **Targeted, AI-assisted restores** (`New-MtRestorePlan`): from the difference between a backup and the live tenant,
  a short script that puts back only what you choose.
- **Exporting a snapshot** (`Export-MtBackup`).

To learn how the store, the catalogue and change detection work, read [How Maester Backup works](./how-it-works.md).
