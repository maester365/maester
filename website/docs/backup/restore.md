---
title: Restoring from a backup
description: Plan and run a targeted restore of Conditional Access policies, named locations, groups and the authorization policy from a Maester Backup snapshot, and add a restore recipe for another type.
since: '3.1'
sidebar:
  order: 4
---

# Restoring from a backup

Maester Backup restores one object, or a few, at a time. You name what to put back; Maester compares it with the
tenant, shows you a plan, and only after you confirm writes the difference and reads each object back to check it.
It never pushes a whole snapshot over your tenant.

:::caution[Preview]
Restores are new in Maester 3.1. Try them on a test tenant first, and review every plan before you run it.
:::

## What can be restored

A type can be restored when it has a **restore recipe**. These ship with Maester:

| Type | Update | Bring back a deleted object with its id | Recreate with a new id |
| --- | --- | --- | --- |
| `entra/conditional-access-policy` | Yes | Yes, for a signed-in admin, within 30 days | Yes |
| `entra/named-location-policy` | Yes | Yes, for a signed-in admin, within 30 days | Yes |
| `entra/group` | Yes, with members and owners | Microsoft 365 groups, within 30 days | Yes, members and owners are added back |
| `entra/authorization-policy` | Yes | (one per tenant) | (one per tenant) |

Any other type shows a blocked step that says it has no recipe yet. See [Adding a restore recipe](#adding-a-restore-recipe).

## Sign in

Restoring needs write permissions, so they are never part of Maester's default sign-in. Ask for them only in the
session that restores:

```powershell
Connect-Maester -Restore
```

Sign in as an admin where you can. Microsoft Graph brings a deleted Conditional Access policy or named location back
with its id only for a signed-in admin; signed in as an app, Maester recreates it with a new id instead. To give an
app the permissions, create a separate one: `New-MtMaesterApp -Name 'Maester Restore' -Restore`.

## Plan

```powershell
Get-MtBackupObject -Type 'entra/conditional-access-policy' -Name 'Block legacy authentication' |
    New-MtRestorePlan
```

`New-MtRestorePlan` reads the tenant but changes nothing. It returns one row per step:

| Action | What it does |
| --- | --- |
| `noChange` | The tenant already matches the backup. |
| `update` | Sends only the properties that differ (`Properties` lists them). |
| `undelete` | Brings a deleted object back from the recycle bin with its original id. |
| `create` | Recreates a deleted object from the backup. It gets a new id. |
| `children` | Adds back members or owners that are missing. Those in the tenant but not in the backup are kept. |
| `blocked` | Cannot run; `Reason` says why and what to do. |

The plan follows what each object depends on. A Conditional Access policy that names a deleted named location or
group needs it first, so the plan puts it first:

- If it is in the recycle bin, the plan brings it back with its id.
- If not, the plan recreates it only when you add `-IncludeDependencies`, and points the policy at the new id.
- To point the policy at an object that exists instead, map it: `-Map @{ '<id in the backup>' = '<id in the tenant>' }`.

Each plan is saved in the backup store, in `restores/<planId>/plan.json`.

## Run

```powershell
Invoke-MtRestore -PlanId 20261227T043000Z-1a2b3c4d
```

Or pipe the plan straight in: `New-MtRestorePlan ... | Invoke-MtRestore`. For each step, `Invoke-MtRestore`:

1. checks the object has not changed in the tenant since the plan was made (if it has, the step stops; make a new
   plan, so the restore does not undo that change);
2. sends the step's requests, at most one a second for Conditional Access, which Graph limits;
3. reads the object back, for up to a minute, until it matches the backup.

Every step is written to the plan's journal, `restores/<planId>/journal.ndjson`. When a step fails, the run stops.
Fix the cause and run the same command again: steps that are done are not sent again, and objects that were created
keep the id they were given. You can continue on another machine that opens the same store.

Each object a restore recreates is recorded with its old and new id in `maps/<tenant>_<tenant>.ndjson`. A later plan
follows that record, so it does not create the object a second time.

`Get-MtRestore` lists the plans in a store, and `Get-MtRestore -PlanId <id>` shows how far one got.

## When something fails

Every failure ends with the command to run:

```powershell
Export-MtRestoreDiagnostic -PlanId 20261227T043000Z-1a2b3c4d
```

It writes a zip with the plan, the journal (the request that failed, Graph's status and its error), the recipes and
catalogue entries of the types involved, the backed-up objects, the versions in use, and `PROMPT.md`, which tells an
AI assistant what the files are and what to look for. The tenant id and email addresses are replaced with
placeholders; read the files before you share them, and add `-ExcludeObjects` to leave the backed-up objects out.
Give the zip to your AI assistant, or attach it to a [GitHub issue](https://github.com/maester365/maester/issues).

## Adding a restore recipe

A recipe is a JSON file, `powershell/assets/backup/restore/<service>/<type>/recipe.json`, named after the
[catalogue](./catalogue.md) type it restores. It holds facts about the type's write API, not code:

| Field | What it says |
| --- | --- |
| `type`, `apiVersion` | The catalogue type, and the Graph version the writes use. |
| `listPath`, `itemPath` | Where a create is posted, and the path of one object (`{id}` is its key). |
| `singleton` | One object per tenant, updated at `itemPath`. |
| `operations` | Which of `update`, `undelete` and `create` the type supports, in the order they are tried. |
| `permissions` | The Graph permissions the writes need. `Connect-Maester -Restore` asks for them. |
| `readOnly` | Properties Graph sets itself and refuses in a write (dotted paths). |
| `createOnly` | Properties that can be set only when the object is created. |
| `alwaysSend` | Properties every write must carry, such as `@odata.type` for a named location. |
| `serverDefaults` | Properties Graph fills in when they are not sent; not compared when the backup has no value. |
| `unorderedArrays` | Arrays whose order does not matter. |
| `naturalKey` | The properties that name the object for a person, used to warn about a look-alike before a create. |
| `dependsOn` | Each reference to another object: a JSON path, the type it names, and values to `ignore` such as `All`. |
| `children` | Relationships written one by one, such as group members: the add path and body, and `skipWhenSet`. |
| `blockWhen` | A property value that means the object cannot be restored, with the reason shown. |
| `undelete` | The recycle bin paths, and `delegatedOnly` when Graph allows it only for a signed-in admin. |
| `rateLimitPerSecond`, `risk`, `notes` | How fast writes may go, how careful to be, and what a reviewer should know. |

The engine checks every recipe when it loads. Copy the closest recipe that ships with Maester, give it the
offline evals below, then test it with the restore commands against a test tenant. Open a pull request with the
recipe, its eval scenarios and what you tried.

## Offline restore evals

Every recipe passes a standard set of evals with no tenant, on every pull request. Each eval is a scenario: the
objects as backed up, the tenant before the restore, and what the plan and the run must do. The unit tests plan and
run the restore against an emulated tenant that remembers writes (`Enable-MtGraphFixture -Mode Emulate`), so a PATCH
shows in the next read, a create gets a new id, and an undelete moves the object out of the recycle bin.

| Eval | What it checks |
| --- | --- |
| R1 No change | The backup equals the tenant, or differs only in volatile properties: the plan writes nothing. |
| R2 One property changed | The plan is one PATCH holding only that property. |
| R3 Object deleted | Undeleted from the recycle bin with its id, or created without read-only properties, with every reference resolved. |
| R4 Children changed | A missing member or owner is added back with the type's own call; others in the tenant stay. |
| R5 Missing reference | An object that names something gone and not in the backup is blocked, naming it; nothing is sent. |
| R6 Idempotent | After a run that succeeded, a second plan writes nothing. Every scenario checks it. |
| R7 Errors | A 429 or 5xx is retried; a 400 or 403 stops the run at that step and reports Graph's error. |
| R8 Dry run | Planning sends no write. Every scenario checks it. |
| R11 to R13 Dependencies | A deleted named location is recreated (with `-IncludeDependencies`) or undeleted before the policy that names it, and the policy points at its id; without the switch both are blocked. |

A recipe needs scenarios for R1, R2 and R7, plus R3 when it can create or undelete, R4 when it has children and R5
when it has `dependsOn`. A unit test fails a recipe that lacks one. Two evals of the design wait for later work: R9
(refusing a property or `@odata.type` the recipe has not seen) and R10 (bodies that match ones Graph accepted in a
recorded live run).

A scenario is a folder, `powershell/tests/fixtures/restore/<service>/<type>/<scenario>/`, named after its eval
(`r2-one-property`), with fake ids that start `fa4efa4e` and fake domains:

| File | What it holds |
| --- | --- |
| `scenario.json` | `eval`, `description`, the connection (`context.tenantId`), the `targets` to restore, `options` (`includeDependencies`, `map`) and `apply` (run the plan, or only plan it). |
| `backup.json` | The objects as backed up: `type`, `key` and `object`, as Graph returns them. |
| `live.json` | The tenant before the restore: `objects`, `deleted` (in the recycle bin) and `faults`, each a `method`, a regular expression over the `path`, a `status`, an optional error `body` and how many `times` (0 for every request). |
| `expected-plan.json` | The plan's steps in order (`type`, `key`, `action`) and each step's `status` after the run. |
| `expected-requests.json` | The writes the run sends, in order: `method`, `path` (without the API version), Graph's `status` and the `body`. |
| `expected-after.json` | Optional: properties objects must have afterwards, or `"deleted": true`. |

Run them with `./powershell/tests/pester.ps1 -Include 'RestoreScenarios*'`. To write the expected files of a new
scenario, set `MAESTER_RESTORE_EVAL_DUMP` to a folder and run them: each scenario writes what it planned, sent and
got there. Read it, check it is what Graph should get, and save it as the scenario's `expected-*.json`.
