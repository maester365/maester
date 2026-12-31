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

:::tip[A different approach to restore]
Maester's focus is security, so the primary purpose of Maester Backup is to take snapshots of your tenant's
configuration, so it is easy to go back and review what changed. Restore has always been the hard part of
configuration backup. We believe that with AI and Maester's skills, an AI agent can write a just-in-time script that
restores exactly the objects you need back, from the backup, the API each type was read from and, where Maester knows it, the API that writes it back. For the
types people restore most, Maester also ships tested restore recipes that need no AI. See
[what can be restored](./restore-coverage.mdx) for every object, by product, and
[help us restore more](./restore-coverage.mdx#help-us-restore-more): every recipe you share works for everyone.
:::

:::note[Preview]
Maester Backup is new in Maester 3.1 and is a preview. The commands and the store format may still change. Please try
it, especially on large tenants, and [tell us what breaks](https://github.com/maester365/maester/issues).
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
  Restores are small and targeted instead: you pick what to put back, review a plan of exactly what will change,
  and Maester writes only that and reads it back, with a restore recipe or with a script an AI agent writes for you.
  See [Restoring from a backup](./restore.md) and [what can be restored](./restore-coverage.mdx).

## What it covers today

The [backup catalogue](./how-it-works.md#the-catalogue) lists every configuration type Maester Backup knows. It
started from every configuration resource in [Microsoft365DSC](https://github.com/microsoft/Microsoft365DSC) and adds
what Maester's own checks and the [Zero Trust Assessment](../packs/zero-trust-assessment.md) read.

Today `Backup-MtTenant` reads the types that come from Microsoft Graph:

- **Entra ID**: Conditional Access, named locations, authentication methods and strengths, cross-tenant access,
  PIM role settings and schedules, entitlement management and lifecycle workflows, app consent policies, domains and
  more
- **Intune**: device configurations and their assignments, compliance policies, settings catalog, app protection
  policies with the apps they cover, enrolment, scripts and remediations with their content, roles and more
- **Global Secure Access**: forwarding profiles, filtering policies and rules, remote networks and Private Access
- **Copilot** settings and policies
- **Defender**: custom detection rules and attack simulation automations
- **Microsoft 365 admin settings** read through Graph (Forms, To Do, people settings, report settings and others), the
  SharePoint tenant settings Graph exposes, Places and Exchange role definitions

It also reads the settings of three services through their admin APIs, the REST APIs their PowerShell modules use,
without loading the modules. Connect them with `Connect-Maester -UseRest` (or give Maester a token with
[`Set-MtServiceToken`](../commands/Set-MtServiceToken)), and each run backs them up too:

- **Exchange Online**: accepted and remote domains, connectors, transport rules and config, anti-spam, anti-phishing,
  anti-malware, Safe Links and Safe Attachments policies and rules, quarantine policies, DKIM, sharing and OWA
  policies, role groups and assignment policies, the organization config and more
- **Purview** (Security & Compliance): sensitivity labels and label policies, DLP policies and rules, sensitive
  information types and keyword dictionaries, retention policies, rules and labels, the file plan, adaptive scopes,
  alert policies and role groups
- **Teams**: meeting, messaging, calling, app, channel, events and voice policies, external access, federation, guest,
  client and meeting configuration, emergency calling and dial plans, and more

A run with no token for one of these services backs up everything else and lists that service's types as skipped.

With `Connect-Maester -Service Azure`, it also reads the governance settings of Azure, Microsoft Fabric and the Power
Platform, through Azure Resource Manager, the Fabric admin API and the Power Platform admin API:

- **Azure**: the management group tree, subscriptions and the subscription policy, role assignments and custom role
  definitions, PIM role assignment and eligibility schedules, Azure Policy assignments, custom definitions and
  initiatives and exemptions, Defender for Cloud plans and security contacts, activity log diagnostic settings and
  resource locks. Each is read at every management group and subscription the connection can see. Resources
  themselves (virtual machines, storage accounts, their ARM templates) are not backed up.
- **Microsoft Fabric**: every tenant setting with the groups it applies to, the overrides of those settings on
  capacities, domains and workspaces, domains and their role assignments, tags and external data shares.
- **Power Platform**: the tenant settings, environments with their governance settings, data policies (DLP) with
  their connector configurations and URL patterns, and tenant isolation.
- **Diagnostic settings** of Entra ID, Intune and custom security attributes, which say where their logs are sent.

These need a role beyond Global Reader: see [Azure, Fabric and Power Platform](#azure-fabric-power-platform).
The SharePoint tenant settings, tenant themes and site designs are read over the SharePoint admin REST API. The other
SharePoint types (hub sites, CDN, search and the rest), a few Exchange and Purview cmdlets that need a parameter to list
anything or a role beyond a reader's, and the Teams settings the configuration API does not serve (auto attendants,
call queues) are in the catalogue but not read yet.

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
# Optional: add the Exchange Online, Purview and Teams settings
Connect-Maester -Service ExchangeOnline, SecurityCompliance, Teams -UseRest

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
(`complete` or `partial`), `Types` (how many types were read), `Objects` and `Gaps`, and what changed since the last
snapshot: `NewFiles` (objects the store had no file for yet), `ComparedTypes`, `Added`, `Changed`, `Removed`,
`Unchanged`, `Duration`, and `TypeResults`, one row per type with the same counts. See
[What you see while it runs](#what-you-see-while-it-runs).

Narrow a run with `-Service` or `-Type` (both take wildcards), and use `-WhatIf` to see the Graph reads it would make
without reading or writing anything:

```powershell
Backup-MtTenant -Service entra
Backup-MtTenant -Type 'entra/conditional-access-policy', 'entra/named-location-policy' -WhatIf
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
(Get-MtBackupObject -Type 'entra/named-location-policy' -Name 'Contoso offices' -Raw).Json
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

### Browse backups in the console

`Show-MtBackup` opens the store full screen in the console, so you can look around with the keyboard or the mouse
instead of piping commands:

```powershell
Show-MtBackup
Show-MtBackup -Path ~/backups/contoso -TenantId '<tenant id>'
```

It has four screens:

- **Browse** (`1`): three panes. On the left, the backup's products (Entra ID, Intune and the rest), each opening to
  its types with their object counts and gaps; in the middle, the objects of the selected type; on the right, the
  selected object's JSON. The objects pane draws only the rows on screen, so a type with 100,000 users scrolls as
  quickly as one with ten. `→` or `Enter` moves right (open a product, then its objects, then the JSON), `←` moves
  back, `/` filters the types or the objects by name, and `b` chooses another backup.
- **Search** (`s` or `Ctrl+F`): looks for text inside the objects, not only their names, so a user's UPN, an app ID or
  a group ID finds the objects that hold it. It searches the selected type, its product or the whole backup (`Tab`
  switches), shows each match with the property that holds the text, and lists results while it reads. `Enter` opens
  the match in Browse.
- **Compare** (`2`): what was added, removed and changed between two backups (by default the one you are browsing and
  the one before it; `f` and `t` choose others), with the diff of each change. `s` switches to a side-by-side diff.
- **History** (`h` on an object): the object's versions, each a run of backups in which it did not change, diffed
  with the version before. `l` shows line blame: each line of the object with the backup in which it last changed.

Above each object's JSON is the Graph address it was read from (`u` copies it). A details panel along the bottom, off until `i` turns it on, shows what else the backup recorded about the selected object: the address, its ID, API version, volatile properties, content hash, the file it is stored in and how many versions it has. For a type it shows the service's error when the type was not read. The header shows how long the backup took and which Maester version made it. Times are shown in the computer's time zone. Volatile properties, such as timestamps the service changes on its own,
are hidden; `v` shows them. Move with the arrows (or `j` and `k`), switch panes with `Tab`, copy the selected object's
JSON with `y`, and press `?` for every key and `q` to quit. Click to select (a click on a product opens it, a second
click on an object moves to its JSON) and use the wheel to scroll. `Show-MtBackup` needs an interactive console; in
scripts use `Get-MtBackupObject` and `Compare-MtBackup`.

It also restores. Mark objects with `Space` (in Compare, the changes to undo), choose only some of an object's
properties with `p`, and press `r`: Maester shows the restore plan and writes to the tenant only after you confirm it.
Types without a restore recipe get a prompt for your AI coding agent instead (`a`). See
[Restore from the console](./restore.md#restore-from-the-console).

## What you see while it runs

On a terminal, `Backup-MtTenant` shows the same live dashboard as `Invoke-Maester` does while it runs the tests:

- **The header**: the tenant, and a Snapshot panel with the store, what was selected (`Config`, `Users`, a type, cloud
  only), whether users and groups are read for their changes (incremental) or in full, and the snapshot it compares
  with.
- **The type being backed up**: its service and name (`Entra ID · User`), its place in the run (`Stage 20 of 174`), what
  it is doing (counting, reading from Graph, reading the members of 98 groups, writing), and the name of each object
  as it is written, with a bar of the objects done against the total.
- **Totals**: for users, groups, service principals, app registrations and devices, Graph counts the objects first
  (one `$count` request), so the bar has a total from the start; it also moves while the pages of a large list are
  read. Other types are small: their total is known once they are read. An incremental read shows the *changes* the
  delta query returned since the last snapshot, not every user in the tenant, and says so.
- **Changes as it goes**: each object is compared with the last snapshot of the store that backed up its type, by
  its content hash. The type shows how many objects were added, changed and unchanged; when it is done, the objects
  the earlier snapshot had and this one does not are counted as removed. A Changes panel adds them up for the run,
  with the gaps so far. The first backup of a type, or one read in another scope (`-CloudUsersAndGroupsOnly`), has
  nothing to compare with and says so.
- **The run so far**: types done of the total, objects written, new files, gaps and the time, and a line for each
  type that finished.

The dashboard is redrawn at most ten times a second, so it does not slow a large backup down. When the run ends it
gives the screen back and writes a summary:

```text
 Maester Backup · partial
 Service               Types  Objects  New files    Added  Changed  Removed   Gaps
 Entra ID                 76      734         15        0        0        0      3
 Exchange Online           7      106          0        0        0        0      0
 Intune                   56       80          2        0        1        0      8
 Global Secure Access     16       21          0        0        0        0      0
 Graph                    11       11          0        0        0        0      1
 Copilot                   5        6          0        0        0        0      2
 SharePoint                1        1          0        0        0        0      0
 Defender                  2        0          0        0        0        0      0
 ─────────────────────────────────────────────────────────────────────────────────
 ! 174 types  959 objects (17 new files, 942 already in the store)  +0 added  ~1 changed  -0 removed  958 unchanged  (3:19)
 Changes     against the last snapshot that read each type; 14 types were not compared (first backup of it, another scope, or not read in full)
 Incremental entra/group (0 changes), entra/user (0 changes)
 Gaps        10 notLicensed: copilot/catalog-package, entra/identity-governance-lifecycle-workflow, entra/identity-governance-lifecycle-workflow-custom-task-extension, entra/lifecycle-workflow-settings, intune/alert-rule-windows365, intune/azure-network-connection-windows365 and 4 more
             3 forbidden: copilot/limited-mode, intune/device-enrollment-scope-configuration-mam, intune/device-enrollment-scope-configuration-mdm
             1 failed: graph/todo-settings
 Snapshot    20261226T200730Z_<tenant-id>
 Manifest    ./backup/snapshots/20261226T200730Z_<tenant-id>.json
 Compare-MtBackup -Path './backup' shows each change
```

`Compare-MtBackup` lists each change with the properties that changed.

In CI, with output redirected to a file or a pipe, or with `MAESTER_OUTPUT_MODE` set to `Stream` or `Plain` (the
same switches as `Invoke-Maester -OutputMode`), nothing is redrawn: the run writes its header, a line for each large
data set, each type with a gap and each type with changes, a progress line every ten seconds, and the summary.
`NO_COLOR` turns the colours off. With `-Verbose` the dashboard gives way to a status line, so the verbose messages
can scroll. All of it goes to the host, never to the pipeline: the summary object is still the only output.

With `Invoke-Maester -Backup`, the backup shows its progress in a box of the run's dashboard, after the reports, and
its summary is written under the summary of the tests, without the table of services. With `-OnEvent` the progress
also comes as `backup.*` [run events](../configuration/run-events.md#backup), for an app of your own to show.

## Large data sets

Some types hold a lot of objects: every user, every group with its members, every service principal. They are the
**directory tier** of the catalogue. `Backup-MtTenant` with no options backs up the configuration only; you ask for
the large data sets with `-All` (all of them) or `-Type` (some of them):

```powershell
# The configuration only (the default)
Backup-MtTenant

# The configuration and every large data set
Backup-MtTenant -All

# The configuration, the users and the groups
Backup-MtTenant -Type Config, Users, Groups

# Only the service principals and app registrations
Backup-MtTenant -Type ServicePrincipals, Applications

# The configuration, and the users and groups created in the cloud
Backup-MtTenant -Type Config, Users, Groups -CloudUsersAndGroupsOnly

# In a monitoring run: everything
Invoke-Maester -Backup -BackupAll
```

`-Type` takes catalogue types, such as `entra/conditional-access-policy` (wildcards allowed), and these categories:

| Category | Types | What is stored |
| --- | --- | --- |
| `Config` | every config-tier type | The configuration: what `Backup-MtTenant` backs up with no options. |
| `Users` | `entra/user` | Each user's directory object: identity (UPN, names, mail, proxy addresses), account settings (enabled, user type, password policies, usage location), organisation details, licence assignment as the user holds it (`assignedLicenses`), on-premises sync attributes, and the id of the user's manager. |
| `Groups` | `entra/group` | Each group's settings (type, membership rule, visibility, role-assignable, licences) and its direct `members` and `owners`, as sorted ids. Members include the service principals in a group, which Graph's delta query returns and v1.0 `GET /groups/{id}/members` leaves out, so a group with one shows as changed (`members`) when compared with a snapshot from a Maester version before delta queries. |
| `ServicePrincipals` | `entra/service-principal` | Each service principal (enterprise app), Microsoft's own included, with its `owners` as sorted ids and `appRoleAssignedTo`: the users, groups and apps that have been given its roles, application permissions included. |
| `Applications` | `entra/application` | Each app registration, with its `owners` as sorted ids. |
| `Devices` | `entra/device` | Each Entra device object (not Intune's managed devices), with the ids of its registered owners. |
| `PermissionGrants` | `entra/oauth2-permission-grant` | Each delegated permission consent, for all users or for one. |

How the options combine:

- A value of `-Type` with a `/` is a type; a value without one is a category. An unknown category is an error that
  lists the valid ones. Categories match in any case (`users` is `Users`).
- A large data set is read when `-Type` names its category or its exact type (`-Type entra/user`), with no other
  switch. A wildcard picks config types only: `-Type 'entra/*'` backs up the Entra configuration, not every user.
- `-Type` without `Config` leaves out the rest of the configuration: `-Type Users` backs up the users and nothing else.
- `-All` is everything, so it cannot be used with `-Type` (PowerShell refuses the pair). `-Service` narrows either:
  `-All -Service entra` is the Entra configuration and every large data set.
- `Invoke-Maester` has `-BackupAll` only. For anything finer, run `Backup-MtTenant` after `Invoke-Maester` in the same
  script.

### Cloud users and groups only

`-CloudUsersAndGroupsOnly` leaves out the users and groups synced from on-premises Active Directory
(`onPremisesSyncEnabled`), for a tenant whose AD is backed up on its own. It applies to `entra/user` and `entra/group`
and to nothing else; with neither in the run it warns and changes nothing.

- **Groups** are filtered by Graph (`$filter=onPremisesSyncEnabled ne true`, an advanced query), so the members and
  owners of a synced group are never read: in a tenant that syncs most of its groups, that is most of the run. The
  delta query, which Graph cannot filter that way, gives only the link for the next run's changes, so a full read
  takes each cloud group's members and owners from a read of its own (v1.0 `GET /groups/{id}/members`, which leaves
  out service principal members); an incremental run applies the member changes the delta query reports, service
  principals included.
- **Users** are read in full and the synced ones are left out before they are stored. Graph rejects that filter on a
  read that also asks for each user's manager (`$expand=manager`), and the users are one page of 999 per request
  either way, so leaving them out afterwards costs little.

The manifest records the option, and a type read with it carries `scope: cloudOnly`. A comparison between a run with
it and one without gives one `NotCompared` row for each of the two types (`complete (all) → complete (cloud only)`),
never each synced user or group as removed. Compare two runs made the same way to follow changes.

**Each relationship is stored once, on the side that owns it.** A group's members are stored on the group, never as
a user's `memberOf`; app role assignments are stored on the service principal that grants the role. Transitive
membership and the other reverse views are not read: they follow from the snapshot. Objects refer to each other by
id, and the snapshot itself turns an id into a name (`Get-MtBackupObject -Type entra/user -Key <id>`).

**What is left out.** Each type keeps to configuration. Sign-in activity, the last password change and directory sync
times are not read, since they change on their own. A few values that change by themselves but still say something
(a group's renewal date, a device's OS version and compliance state) are stored but marked volatile, so they never
show as a change. Mailbox, OneDrive and Teams content is never read. Graph never returns passwords or client secrets.

**A run without them does not lose them.** The manifest records what the run selected (`selection`: `all`, `type`,
`service`, the large data sets it read as `categories`, and `cloudUsersAndGroupsOnly`; `Selection` and
`CloudUsersAndGroupsOnly` on the rows of `Get-MtBackup`), and lists every type the run did not read as `skipped`.
When you compare a snapshot that has them with one that does not, each of those types is one `NotCompared` row, never
every user reported as removed. To follow changes to users and groups, compare two snapshots that both include them:

```powershell
$runs = @(Get-MtBackup | Where-Object Selection -EQ 'All' | Select-Object -Last 2)
Compare-MtBackup -From $runs[0].SnapshotId -To $runs[1].SnapshotId
```

A common pattern is a daily backup of the configuration and a weekly one with `-All`.

### Incremental runs

Users and groups are read with Graph **delta queries**. The first run that reads them reads every one and keeps, in its
manifest, the `@odata.deltaLink` Graph gives at the end of the read. The next run reads only what changed since then
(new, changed and deleted users and groups, members added and taken out), reads each changed object again as a full
read would, and writes a complete snapshot: the users and groups that did not change keep the files they already have,
so the snapshot is as self-contained as one from a full read and compares the same way.

```powershell
# The first run reads every user and group; the next ones read what changed since the last one
Backup-MtTenant -All

# Read everything in full, even when the last snapshot could be continued
Backup-MtTenant -All -Full
```

A run reads a type in full instead, and says why with `-Verbose`, when:

- no snapshot of the tenant in the last seven days read it, or the last one that did has it `partial` or failed;
- that snapshot read it with or without `-CloudUsersAndGroupsOnly` where this run does the other, or the catalogue
  entry has changed since (a property added, say);
- its delta link is not the type's delta query on the connected Graph endpoint (a manifest is a file in your folder,
  so its link is checked before it is used, and never followed anywhere else);
- Graph no longer knows the delta token (Graph keeps one for seven days, and may ask for a fresh start sooner: `410
  Gone`, `syncStateNotFound`), or the read of the changes fails in any other way;
- the full read that the chain of incremental runs started from is more than seven days old. Graph does not track every
  property through delta (a few are kept outside the directory), so a full read comes at least once a week;
- the store lacks the file of an object that did not change (a store copied in part);
- `-Full` is given, or the same PowerShell session has already backed the type up. Maester's session cache answers the
  second run's reads with what the first one saw, so the second run reads the type in full, mostly from that cache, and
  keeps no delta link (those responses can be older than a new link, and a change between the two would be missed), so
  the run after it reads the type in full again. `Clear-MtGraphCache` starts afresh. The cache of the checks that
  `Invoke-Maester` runs does not count: `Invoke-Maester -Backup` keeps its links.
- the Graph endpoint of the connection cannot be resolved (`Get-MgEnvironment`), so the delta link cannot be checked.

The manifest records how each type with a delta query was read: `delta.read` is `full` or `incremental`, and the
summary `Backup-MtTenant` returns lists the types it read incrementally (`Incremental`).

Service principals and app registrations are not read incrementally: their list reads each whole object, and a delta
query without a property list tracks only some of their properties. Devices and permission grants are read in full
every time.

### Size and time

Users, groups, devices and grants are read in pages of 999 (service principals come in smaller pages, since Microsoft's
own carry large app role lists). The members and owners of every group come from one delta query
(`/groups/delta` with `$select=...,members,owners`), many groups to a page, and the owners of every service
principal and app registration from theirs (`$select=owners`), instead of one read per object. That leaves one read per
object for the app role assignments of each service principal (`appRoleAssignedTo`, which delta does not return),
batched twenty to a Graph request, and for the members and owners of a group created while the run reads.

For a large tenant, with 100,000 users and devices, 50,000 groups, 10,000 service principals and 5,000 app
registrations, a full run is about:

| Reads | Requests |
| --- | --- |
| Lists of users, groups, devices, service principals, apps and grants | about 450 pages |
| Members and owners of 50,000 groups (delta query) | about 500 pages, plus more for groups with very large memberships |
| Owners of service principals and apps (delta queries) | about 100 pages |
| App role assignments of 10,000 service principals | 10,000 reads in 500 batch requests |
| **In all** | **about 1,550 HTTP requests**, down from 7,000 (125,000 Graph reads) one read per group |

On the demo tenant a page took about half a second and a batch of twenty reads about 2.5 seconds, which puts a full run
at that size at **about 35 minutes**, down from four to five hours; expect Graph to throttle now and then too (Maester
waits and retries). An incremental run reads the users and groups that changed (a delta page of changes, then each
changed object again, twenty to a request) instead of 150 list pages and 500 delta pages; the service principals,
apps, devices and grants are read as in a full run, so their 500 batches of app role assignments are most of what is
left. Measured on the demo tenant (61 users, 98 groups, 879 service principals, 178 apps, with the configuration):
`-All` took 492 seconds and 354 requests before, 325 seconds and 302 requests (58 batches instead of 121) with delta
queries, most of it the configuration and the app role assignments.

The first snapshot stores every object, a few hundred megabytes for a tenant this size; later snapshots store only
the objects that changed. A run holds Graph's responses in Maester's session cache until it ends, so give it memory to
match (up to a gigabyte at this size): a GitHub-hosted runner is fine, an Azure Automation cloud sandbox is not.

`-WhatIf` lists the reads, and says which option adds each large data set (`[added by -All]`,
`[added by -Type Users]`) and what `-CloudUsersAndGroupsOnly` changes:

```powershell
Backup-MtTenant -All -WhatIf
Backup-MtTenant -Type Users, Groups -CloudUsersAndGroupsOnly -WhatIf
```

### Privacy

With `-All` or `-Type Users`, the store holds personal data: the names, email addresses, phone numbers, job titles,
office locations and managers of everyone in your directory. Keep it as private as the directory itself, apply your
retention rules to it, and remember that a snapshot in git keeps that data for as long as the history does. Run
`Backup-MtTenant` with no options if you only need the configuration.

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
sign-in can run `-All`: **User.Read.All**, **Group.Read.All**, **Member.Read.Hidden** (the members of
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

### Exchange Online, Purview and Teams {#exchange-purview-teams}

These services are read with their admin roles, not Graph permissions. A user who signs in with
`Connect-Maester -UseRest` needs a role that can read each service's configuration: **Global Reader** covers all three.
An app needs the **Exchange.ManageAsApp** application permission of Office 365 Exchange Online with an Exchange role
(View-Only Organization Management, or Global Reader in Entra ID) for Exchange Online and Security & Compliance, and
the Teams Administrator or Global Reader role for Teams. A cmdlet the role cannot run is a `forbidden` gap for its type.

The reads run in the background while the Graph types are read, four at a time per service, so they add little to a
whole backup. On their own, Exchange Online and Teams take about 20 seconds in a small tenant; Security & Compliance
answers slowly and takes about two minutes.

### Azure, Fabric and Power Platform {#azure-fabric-power-platform}

These are read with the Azure connection `Connect-Maester -Service Azure` makes, and the Fabric and Power Platform
tokens it gets with it. Global Reader cannot read the Fabric or Power Platform admin APIs, so a user or app needs:

- **Azure**: the **Reader** role at the tenant root management group, so every management group and subscription is
  read. Reader on some subscriptions backs up those. A connection that cannot list the management groups still reads
  the subscriptions it sees.
- **Microsoft Fabric**: the **Fabric Administrator** role. An app needs the Fabric tenant setting that lets service
  principals use the read-only admin APIs, with the app in its security group. External data shares are read only where
  the **External data sharing** tenant setting allows the caller; elsewhere that one type is a gap.
- **Power Platform**: the **Power Platform Administrator** role. An app must be registered as a Power Platform
  management app (`New-PowerAppManagementApp`).

A service the connection cannot read is a `forbidden` gap for each of its types, and the run backs up everything else.
With no Azure connection the types are skipped, as for a service with no token.

## Continue a backup that stopped

With `-CheckpointPath`, a backup saves each finished type in a file. When it stops part way, run the same command
again: it keeps the types it finished and reads the rest.

```powershell
Backup-MtTenant -All -CheckpointPath ./maester-backup.checkpoint
```

See [Continue a stopped run or backup](../configuration/continue-a-run.md).

## Run it on a schedule

A backup is most useful when it runs every day without anyone thinking about it. If you already
[monitor your tenant with Maester](../monitoring/readme.mdx) in a pipeline, add `-Backup` to `Invoke-Maester`. After
the tests, it takes a snapshot with the same connection and session cache:

```powershell
Invoke-Maester -Backup -BackupPath ./maester-backup
```

`-Backup` is off by default. `-BackupPath` defaults to `./maester-backup`. Add `-BackupAll` to back up every one of the
[large data sets](#large-data-sets) too; to pick some of them, or to leave out synced users and groups, use
`Backup-MtTenant -Type` and `-CloudUsersAndGroupsOnly`. A backup that fails writes a warning and does not fail the test run. To control the backup yourself (`-Type`, `-Service`, or its summary), run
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

Maester Backup is in **preview**. Phase 1 covers backup and compare for the Graph-based types and the Exchange
Online, Purview and Teams settings. Feedback is very
welcome on [GitHub](https://github.com/maester365/maester/issues) or [Discord](https://discord.maester.dev).

## Who changed what between runs

Snapshots show how the tenant looked at each run. To see every change in between, and who made it, save the Entra and
Intune audit history of the key configuration types with the backup: `Backup-MtTenant -AuditHistory`. See
[Audit history](./audit-history.md).

## What's next

These are planned. They are not in Maester yet:

- **SharePoint**, through the REST transport, and the Exchange Online and Purview cmdlets that need a parameter to
  list anything.
- **Faster directory backups**: the app role assignments of service principals still take one read each, and batches
  are sent one after another; the group PIM schedules need the PIM-enabled groups first.
- **Restore recipes for more types**: Conditional Access policies, named locations, groups and the authorization
  policy can be [restored](./restore.md) today; Intune and the other services come next.
- **Exporting a snapshot** (`Export-MtBackup`).

To learn how the store, the catalogue and change detection work, read [How Maester Backup works](./how-it-works.md).
