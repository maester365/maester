---
title: Audit history
description: Fill the gaps between daily backups with who changed what, from the Entra and Intune audit logs.
since: '3.1'
sidebar:
  label: Audit history
  order: 6
---

# Audit history

A snapshot shows how your tenant looked when `Backup-MtTenant` ran. If a Conditional Access policy was changed twice
between two daily runs, the snapshots show only the result, and never who made the change.

The tenant's audit logs record every change, with who made it and when. They are far too large to keep whole: a
small tenant writes tens of thousands of Entra audit events a month, most of them reads. `Backup-MtAuditHistory`
reads only the events about the configuration that rarely changes and matters most, and saves them next to the
snapshots in the backup store:

- **Entra** (directory audit logs, kept by Microsoft for 30 days with Entra ID P1 or P2, 7 days without):
  Conditional Access policies, named locations, authentication contexts, security defaults, continuous access
  evaluation, the authentication methods policy, authentication strengths and the role settings of Privileged
  Identity Management.
- **Intune** (Intune audit events, kept for two years): compliance policies, configuration profiles, settings
  catalog policies, endpoint security policies, scripts, app protection and app configuration policies, enrollment
  settings and the tenant's Intune settings.

Users, groups and other directory objects change all day, so they are left out unless you name the ones that matter
to you with `-KeyObject` (see [Key users, groups and apps](#key-objects)).

```powershell
# Read the audit history once, with the snapshot
Backup-MtTenant -AuditHistory

# Or on its own, into the same store
Backup-MtAuditHistory -Path ./maester-backup

# The changes to one Conditional Access policy
Get-MtBackupAuditHistory -Type entra/conditional-access-policy -Key fa4efa4e-0000-4000-8000-00000000ca01

# The types it reads
Get-MtBackupAuditHistory -ListTypes
```

## What a change holds {#changes}

Each change names the object by its catalogue type and its key in the store, so it lines up with the object's
versions in the snapshots. A change has:

- `at` (UTC), `source` (`entra` or `intune`), `activity` and `operation` as the audit log names them, and `result`.
- `actor`: the user (`upn`, `id`, `ipAddress`) or the app (`app`, `id`) that made the change.
- `kind`, which says how much the audit log recorded:
  - `full`: the whole object before and after the change (`before` and `after`), as Graph JSON. Conditional Access
    policies and named locations are recorded this way.
  - `properties`: each changed property with its old and new value (`properties`: `name`, `path`, `old`, `new`).
    `path` is the property's place in the backed-up object, such as `$.passwordRequired`, or `$.assignments` for a
    change to an assignment.
  - `whoOnly`: who changed the object and when. The audit log does not record the values, as for settings catalog
    policies, so the snapshot before and after shows what changed.

The audit log's own copy of an object can leave out properties that are not set, so compare only the properties
that both the audit copy and the backed-up object hold.

Values of the properties a backup redacts for the type, such as passwords and pre-shared keys, are saved as
`[redacted]`, the same as in the snapshots.

## When it runs {#runs}

The first run reads each audit log as far back as it is kept. Each later run reads from where the last one ended,
with a few minutes of overlap, and an event is saved only once. To read everything again, such as for a store that
missed the audit history for a while, add `-Backfill`:

```powershell
Backup-MtAuditHistory -Backfill
```

Run it at least once within each log's retention (seven days for Entra without P1 or P2) so no change is missed.
Running it with each `Backup-MtTenant` run, through `-AuditHistory`, does this for you.

## Key users, groups and apps {#key-objects}

Add the object ids of the users, groups, service principals, apps or devices you want to follow, such as break-glass
accounts, admin groups or the app that holds the most permissions. Their Entra audit events are saved with the rest.

```powershell
Backup-MtTenant -AuditHistory -AuditKeyObject 'fa4efa4e-0000-4000-8000-000000000c01', 'fa4efa4e-0000-4000-8000-00000000a001'
```

## Permissions {#permissions}

`Backup-MtAuditHistory` reads `auditLogs/directoryAudits` with **AuditLog.Read.All** and
`deviceManagement/auditEvents` with **DeviceManagementApps.Read.All**. Both are in the scopes `Connect-Maester` asks
for by default. A signed-in user also needs a role that can read the logs, such as Reports Reader, Security Reader or
Global Reader.

When a log can't be read (no permission, or no licence), the run says so for that source and goes on with the other.
The next run reads that source from the start of its retention.

## Where it is saved {#store}

The audit history is kept per tenant in the store's `audit` folder, apart from the objects and manifests:

```text
maester-backup/
  audit/<tenantId>/<yyyy-MM>.jsonl   one change per line, in the month of the change
  audit/<tenantId>/state.json        for each source: what was read, and the result of the last run
```

Snapshots never refer to the audit history, so you can delete a month's file to free space without touching the
backups.
