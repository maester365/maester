---
name: maester-restore-recipe
description: >-
  Write, test and contribute a Maester Backup restore recipe for a Microsoft 365 configuration
  type that has none, so Maester can restore it without AI. Use when a Maester restore plan says
  "There is no restore recipe for <type>", when asked to add restore support for a backup type,
  to test a restore recipe in a test tenant with Invoke-MtRestoreEval, to generate restore mock
  data, or to open a pull request with a recipe. Covers New-MtRestoreRecipe, every recipe field,
  the eval section, MAESTER_RESTORE_RECIPE_PATH, reading eval-report.md and fixing failures.
metadata:
  audience: "Maester users and contributors, and their AI agents"
  summary: "Drafts a restore recipe, tests it live in a test tenant with Invoke-MtRestoreEval, and prepares the pull request with its mock data."
  ship-in-module: "true"
---

# Maester restore recipe

Maester Backup restores configuration with **recipes**: one JSON file per backup catalogue type
that says how its objects are written back to Microsoft Graph. The engine does the rest: it plans
each restore, writes only what differs, and checks the result. A type without a recipe cannot be
restored. This skill adds one, the way a careful contributor would: draft it, check it against the
Graph documentation, test it live in a **test tenant**, and share it with the mock data the test
produced.

Reference: <https://maester.dev/docs/backup/restore> (the recipe fields, the live and offline evals).

## Rules you never break

1. **Test tenants only.** Run `Invoke-MtRestoreEval` only in a tenant the person confirms is a test
   tenant. Before the first run, show them the connected tenant (`Get-MgContext`: `TenantId`,
   `Account` or `AppName`) and ask "Is this a test tenant I may create and delete test objects in?".
   Never assume.
2. **Ask before every command that writes to a tenant**: `Invoke-MtRestoreEval` and
   `Invoke-MtRestore`. Say what it will create, change or delete. Planning (`New-MtRestorePlan`) and
   `-WhatIf` only read.
3. **Never test a recipe by restoring real objects.** The eval creates its own objects, named
   `MaesterRestoreEval-<type>-<run>`, and refuses to delete anything else. Do not work around that.
4. **Never weaken a safety value.** An eval must not enable a Conditional Access policy, trust a
   location, grant consent or assign a role. Put such values in the recipe's `eval.never`.
5. **Share only fake data.** Commit only the recipe, the scenarios the eval wrote and its
   `eval-report.md`. Never commit the eval's `store/` folder, `eval-result.json`, a backup, tokens or
   anything with real ids, names or domains.
6. **Ask before you open a pull request**, and open it from the person's own GitHub account.

## Before you start

- PowerShell 7.4 or later and a Maester version that has `Invoke-MtRestoreEval`
  (`Get-Command Invoke-MtRestoreEval`). If it is missing, `Update-Module Maester -AllowPrerelease`.
- A connection to the test tenant with the restore permissions:
  `Connect-Maester -Restore` (delegated, as an admin), or an app registration made with
  `New-MtMaesterApp -Restore`. Some writes need a signed-in admin: Graph refuses them app-only, or the
  tenant protects them with Conditional Access authentication context.

## 1. Pick the type

- The type is a backup catalogue type such as `entra/administrative-unit`.
  `Get-MtBackupCatalogue -Service entra | Select-Object type, displayName` lists them.
- If a restore plan blocked it, the plan's reason names the type.
- `New-MtRestoreRecipe` warns when Maester already ships a recipe for it. If one exists, improve that
  one instead (in a clone of the repository) and say why.

## 2. Draft the recipe

```powershell
New-MtRestoreRecipe -Type entra/administrative-unit            # ./restore-recipes/entra/administrative-unit/recipe.json
$env:MAESTER_RESTORE_RECIPE_PATH = (Resolve-Path ./restore-recipes).Path
```

In a clone of maester365/maester, write it where the shipped recipes live instead, and no
environment variable is needed:

```powershell
Import-Module ./powershell/Maester.psd1 -Force
New-MtRestoreRecipe -Type entra/administrative-unit -Path ./powershell/assets/backup/restore -Author <their GitHub login>
```

Ask the person for their GitHub login and pass it as `-Author`: it becomes the recipe's `credits.author`, which
every shipped recipe needs, and maester.dev credits them on its contributors page.

The draft takes the Graph paths and version from the catalogue, guesses the write permissions from
the read ones and marks `id`, volatile and date properties read-only. Everything else is yours to
check.

## 3. Check every field

Read the type's Microsoft Graph documentation: the resource page, and the create, update, delete and
restore pages (the draft's `notes` link the resource page; use the Microsoft Learn MCP server or
search when you can). Open the closest recipe that ships with Maester as an example:
`(Get-Module Maester).ModuleBase` + `/assets/backup/restore/`. Then set:

| Field | How to decide |
| --- | --- |
| `apiVersion`, `listPath`, `itemPath` | Where Graph takes a create (POST) and one object (`{id}`). Prefer v1.0 when the write exists there. |
| `createPath` | Only when the create goes somewhere else than `listPath` (role assignment schedules are made at `/roleManagement/directory/roleAssignments`). |
| `remove` | `{ "path": ".../{id}" }` when objects added after the backup should be removed by a whole-type plan with `-RemoveAdded`. Only for types where an added object is a risk, such as role assignments; add an R14 scenario. Add `keepCaller` (the property naming who the object grants access to) and `keepLast` (kinds the tenant must keep one of: `label` and `where`) for anything that grants admin access, so a restore cannot lock out its runner or the tenant. |
| `operations` | `update` always; `create` when the type can be created; `undelete` when Graph keeps deleted objects (recycle bin). Order = what is tried first. A `singleton` (one object per tenant) is only updated. |
| `permissions` | The least-privileged write permissions on the create and update pages. |
| `readOnly` | Every property Graph sets itself or refuses in a PATCH. A 400 naming a property during the eval means it belongs here. |
| `createOnly` | Properties allowed in a POST but not a PATCH. |
| `alwaysSend` | Properties every write must carry, such as `@odata.type` for a derived type. |
| `serverDefaults` | Properties Graph fills in when not sent, so a backup without them is not a difference. |
| `unorderedArrays` | Arrays Graph may return in another order. |
| `naturalKey` | What a person calls the object (usually `displayName`); used to warn about look-alikes. |
| `dependsOn` | Each property that holds the id of another object (`$.path`, the type it names, values to `ignore`). |
| `updateMethod` | `PATCH` (default) when Graph merges an update; `PUT` when the update page says the object is replaced (settings catalog policies). A PUT sends every property except `createOnly` ones not in `alwaysSend`. |
| `children` | Relationships written one by one (`members`, `owners`): add path and body, remove path. |
| `collections` | Relationships Graph writes as one whole list (Intune `POST {id}/assign` with `assignments`; scripts use `deviceManagementScriptAssignments`): `property`, `path` with `{id}`, `method`, `bodyProperty`, and `createInBody` when the create POST must hold the list. Put the list items' `id`, `source`, `sourceId` and `intent` in `readOnly` and the list in `unorderedArrays`. |
| `blockWhen` | Values that mean "do not restore here", such as `onPremisesSyncEnabled = true`, with a reason. String values are JSON-encoded: `"\"builtIn\""`. The property can be a dotted path (`scheduleInfo.expiration.type`). |
| `kind`, `endpoint`, `commands` | Exchange Online and Purview types only: `kind: "cmdlet"`, `endpoint` `exchange` or `compliance`, and the `get`/`update`/`create`/`remove` cmdlets. No Graph paths, children, collections or undelete. |
| `writable` | Cmdlet types: the update cmdlet's parameters (from its Learn page). Only these are compared and written. |
| `state` | Cmdlet types with an on/off state Set- cannot change (Exchange rules): `property` (State), `enabled`/`disabled` values, `enable`/`disable` cmdlets, `createParameter` (Enabled). Leave the state out of `writable`. A rule's eval sets `parent` to its policy type and uses `"{parent}"` in `create`. |
| `omitWhen` | Cmdlet types: a value the cmdlet refuses (`{"property","value","reason"}`, value JSON-encoded); it is left out of writes and comparisons. |
| `undelete` | `getPath` and `restorePath` of the recycle bin entry, and `delegatedOnly` when only a signed-in admin may restore it. |
| `risk` | `high` for anything that controls sign-in or access, `medium` for most configuration, `low` for cosmetic settings. |
| `notes` | What a reviewer should know: what is and isn't restored, and why. |

The `eval` section tells the live eval how to test the type (not for singletons):

| Field | How to decide |
| --- | --- |
| `create` | The smallest harmless body: `displayName` must start with `{name}`, and a `displayName` in `change` too (`{nickname}` gives letters and digits only). Disabled, assigned to nobody, trusting nothing. |
| `change` | A PATCH of a harmless property, made after the backup, that the restore must put back. |
| `child` | A child property (such as `members`) the eval adds a user to and removes, when the recipe has children. |
| `collection` | `property` and one `item` holding `{group}`: the eval creates an empty security group, writes the item, then clears the list and restores it. Use it for a recipe with collections (an assignment to a group target). |
| `nameProperty` | The property that holds the test object's name when it is not `displayName` (`name` for settings catalog policies, `description` when the display name is too short for the run name). |
| `purgePath` | The recycle bin entry to delete for good, with `{id}`, so the eval can test a recreate and clean up. |
| `never` | `property`, `value`, `reason` for every dangerous value; the eval refuses any plan that would send it. |

## 4. Check it loads, then run the live eval

```powershell
$t = (Get-MgContext).TenantId
Invoke-MtRestoreEval -Type entra/administrative-unit -TenantId $t -TestTenant -WhatIf   # loads and checks the recipe, writes nothing
```

After the person confirms the tenant and the run (rules 1 and 2):

```powershell
Invoke-MtRestoreEval -Type entra/administrative-unit -TenantId $t -TestTenant -GenerateMockData -GitHubLogin <their GitHub login>
```

It creates the test object, backs it up, then changes, deletes and restores it with the same
commands a real restore uses, and cleans up. Read `maester-restore-eval/<run>/eval-report.md`:

| Eval | Passes when |
| --- | --- |
| L1 Round trip, update | the `eval.change` is put back and the object reads back equal to the backup |
| L2 Round trip, undelete / recreate | the deleted object comes back with its id; deleted for good, it is recreated |
| L3 Idempotent | a second plan after each restore writes nothing |
| L4 Children | a removed member is added back |
| L5 Clean up | test objects are gone and no other object of the type changed |

## 5. Fix what fails

| What the report says | Usually means |
| --- | --- |
| 400 naming a property | Add it to `readOnly`, or `createOnly` if only the update refused it. |
| 400 "required" or a missing `@odata.type` | Add it to `alwaysSend`, or to `eval.create`. |
| 401 or 403 | A missing permission in `permissions`, a write Graph allows only for a signed-in admin, or a tenant protected action. Say which; don't loop. |
| L1 or L3 lists differences | A property Graph rewrites: `serverDefaults`, `unorderedArrays`, or `readOnly` when Graph sets it. |
| L2 undelete skipped | `undelete` paths are wrong, Graph doesn't keep this type in the recycle bin, or `delegatedOnly` and the run is app-only. |
| L2 recreate skipped | The eval could not empty the recycle bin (`purgePath`, permissions or protected action). |
| A step failed in a real restore | `Export-MtRestoreDiagnostic` writes a sanitised zip with the plan, journal and errors to read. |

Change the recipe and run the eval again. Stop after three runs that fail the same way and tell
the person what blocks it. Graph's directory reads lag after writes; the eval waits for three reads
that agree, so a one-off difference is not a reason to change the recipe.

## 6. Share it

When the evals pass (a step skipped for a reason the report states is fine; say so in the pull
request):

1. In a clone of maester365/maester on a new branch, put the recipe in
   `powershell/assets/backup/restore/<service>/<type>/recipe.json` and copy the scenarios from
   `maester-restore-eval/<run>/scenarios/<service>/<type>/` to
   `powershell/tests/fixtures/restore/<service>/<type>/`. Read them first: ids must start
   `fa4efa4e`, domains must be `contoso.example`, and nothing from the tenant may remain.
2. Run `./powershell/tests/pester.ps1 -Include 'RestoreScenarios*','MtRestore*'` and fix what fails.
   The offline coverage test needs scenarios for R1, R2, R7 and, when the recipe can create,
   undelete, has children or dependencies, R3, R4 and R5; copy and adapt the shipped scenarios for
   the ones a live run doesn't write (R7, a refused write, is always hand-written).
3. Add the person to the recipe's `credits`: `author` when they wrote it, and the `credits.testedBy` entry that
   ends `eval-report.md` (only a live run that passed has one). When the recipe already ships and they improved
   or fixed it, add them to `contributors` or `fixedBy` (with the issue number) instead of changing `author`.
4. With the person's OK, open the pull request. Paste `eval-report.md` into its description and say
   what was skipped and why.

If they only tested a shipped recipe and don't want to open a pull request, they can open a restore test report
issue (https://github.com/maester365/maester/issues/new?template=4-restore-test-report.yml) with `eval-report.md`,
and a maintainer adds their `testedBy` entry.

If the person only wants to restore their own object, not contribute: once the evals pass, plan the
restore with `New-MtRestorePlan`, show them the plan, and run `Invoke-MtRestore` only when they say
so.
