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
  mail, files or chats. Users, groups and the other large directory data sets are backed up only when you ask for
  them (see [Large data sets](#large-data-sets)).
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

The large directory data sets (users, groups and their members, service principals, app registrations, devices and
consent grants) are read only when you ask for them: see [Large data sets](#large-data-sets).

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

## Large data sets

Some types hold a lot of objects: every user, every group with its members, every service principal. They are the
**directory tier** of the catalogue, and a run reads them only when you add `-IncludeDirectory`:

```powershell
Backup-MtTenant -IncludeDirectory

# In a monitoring run
Invoke-Maester -Backup -BackupIncludeDirectory
```

It is one switch, off by default, for all of these types:

| Type | What is stored |
| --- | --- |
| `entra/user` | Each user's directory object: identity (UPN, names, mail, proxy addresses), account settings (enabled, user type, password policies, usage location), organisation details, licence assignment as the user holds it (`assignedLicenses`), on-premises sync attributes, and the id of the user's manager. |
| `entra/group` | Each group's settings (type, membership rule, visibility, role-assignable, licences) and its direct `members` and `owners`, as sorted ids. |
| `entra/service-principal` | Each service principal (enterprise app), Microsoft's own included, with its `owners` as sorted ids and `appRoleAssignedTo`: the users, groups and apps that have been given its roles, application permissions included. |
| `entra/application` | Each app registration, with its `owners` as sorted ids. |
| `entra/device` | Each Entra device object (not Intune's managed devices), with the ids of its registered owners. |
| `entra/oauth2-permission-grant` | Each delegated permission consent, for all users or for one. |

The rest of the catalogue is read either way.

**Each relationship is stored once, on the side that owns it.** A group's members are stored on the group, never as
a user's `memberOf`; app role assignments are stored on the service principal that grants the role. Transitive
membership and the other reverse views are not read: they follow from the snapshot. Objects refer to each other by
id, and the snapshot itself turns an id into a name (`Get-MtBackupObject -Type entra/user -Key <id>`).

**What is left out.** Each type keeps to configuration. Sign-in activity, the last password change and directory sync
times are not read, since they change on their own. A few values that change by themselves but still say something
(a group's renewal date, a device's OS version and compliance state) are stored but marked volatile, so they never
show as a change. Mailbox, OneDrive and Teams content is never read. Graph never returns passwords or client secrets.

**A run without `-IncludeDirectory` does not lose them.** The manifest records whether the run included the directory
tier (`includeDirectory`, and `IncludeDirectory` on the rows of `Get-MtBackup`), and lists every directory-tier type
of a run without it as `skipped`. When you compare a snapshot that has them with one that does not, each of those
types is one `NotCompared` row, never every user reported as removed. To follow changes to users and groups, compare
two snapshots that both include them:

```powershell
$runs = @(Get-MtBackup | Where-Object IncludeDirectory | Select-Object -Last 2)
Compare-MtBackup -From $runs[0].SnapshotId -To $runs[1].SnapshotId
```

A common pattern is a daily backup of the configuration and a weekly one with `-IncludeDirectory`.

### Size and time

Users, groups, devices and grants are read in pages of 999 (service principals come in smaller pages, since Microsoft's
own carry large app role lists). A group's members and owners, and the owners and app role assignments of every
service principal and app, are one read per object each, batched twenty objects to a Graph request, and a group with
more than 999 members is paged. For a large tenant, with 100,000 users and devices, 50,000 groups, 10,000 service
principals and 5,000 app registrations, that is about:

| Reads | Requests |
| --- | --- |
| Lists of users, groups, devices, service principals, apps and grants | about 450 pages |
| Members and owners of 50,000 groups | 100,000 reads in 5,000 batch requests, plus the extra pages of the largest groups |
| Owners and app role assignments of service principals and apps | 25,000 reads in 1,250 batch requests |
| **In all** | **about 7,000 HTTP requests (125,000 Graph reads)** |

The batches are sent one after another, so the time is mostly their round trips. On a test tenant a batch of twenty
child reads took about 2.5 seconds, which puts a run at that size at **four to five hours**, nearly all of it the
members and owners of the groups; expect Graph to throttle now and then too (Maester waits and retries). A tenant of a
few thousand users and groups takes minutes. Reading only what changed since the last run (Graph delta queries) is
planned, and will make later runs much shorter. The first snapshot
stores every object, a few hundred megabytes for a tenant this size; later snapshots store only the objects that
changed. A run holds Graph's responses in Maester's session cache until it ends, so give it memory to match (about a
gigabyte at this size): a GitHub-hosted runner is fine, an Azure Automation cloud sandbox is not.

`-WhatIf` lists the reads, those of the directory tier included:

```powershell
Backup-MtTenant -IncludeDirectory -WhatIf
```

### Privacy

With `-IncludeDirectory`, the store holds personal data: the names, email addresses, phone numbers, job titles,
office locations and managers of everyone in your directory. Keep it as private as the directory itself, apply your
retention rules to it, and remember that a snapshot in git keeps that data for as long as the history does. Leave
`-IncludeDirectory` off if you only need the configuration.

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
so it follows the catalogue when types are added. They include the permissions of the large data sets, so the same
sign-in can run `-IncludeDirectory`: **User.Read.All**, **Group.Read.All**, **Member.Read.Hidden** (the members of
groups with hidden membership), **Application.Read.All**, **Device.Read.All** and
**DelegatedPermissionGrant.Read.All**. It adds only read permissions (`*.Read`, `*.Read.*` or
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

`-Backup` is off by default. `-BackupPath` defaults to `./maester-backup`. Add `-BackupIncludeDirectory` to back up the
[large data sets](#large-data-sets) too. A backup that fails writes a warning and does not fail the test run. To control the backup yourself (`-Type`, `-Service`, or its summary), run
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
- **Faster directory backups** with Graph delta queries, so a run reads only the users and groups that changed since
  the last one, and the group PIM schedules, which need the PIM-enabled groups first.
- **Targeted, AI-assisted restores** (`New-MtRestorePlan`): from the difference between a backup and the live tenant,
  a short script that puts back only what you choose.
- **Exporting a snapshot** (`Export-MtBackup`).

To learn how the store, the catalogue and change detection work, read [How Maester Backup works](./how-it-works.md).
