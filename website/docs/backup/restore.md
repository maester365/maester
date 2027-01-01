---
title: Restoring from a backup
description: Plan and run a targeted restore of Conditional Access policies, named locations, groups and the authorization policy from a Maester Backup snapshot, from the command line or the Show-MtBackup console, whole objects or single properties, and add a restore recipe for another type.
since: '3.1'
sidebar:
  order: 4
---

# Restoring from a backup

Maester Backup restores one object, or a few, at a time. You name what to put back; Maester compares it with the
tenant, shows you a plan, and only after you confirm writes the difference and reads each object back to check it.
It never pushes a whole snapshot over your tenant.

Maester takes a different approach to restore. Maester Backup is built for security: its first job is to keep
snapshots so you can review what changed. To put something back, a type either has a **restore recipe** that ships
with Maester and restores it with no AI (this page), or an AI agent writes a just-in-time script for it from the
backup. [Restore coverage](./restore-coverage.mdx) lists every object and sub-object with which of the two it has.

:::caution[Preview]
Restores are new in Maester 3.1. Try them on a test tenant first, and review every plan before you run it.
:::

## What can be restored

A type can be restored by `Invoke-MtRestore` when it has a **restore recipe**. The recipes that ship with Maester
are listed, with every type that has none, on [Restore coverage](./restore-coverage.mdx), which is generated from the
recipes on every build. They include Conditional Access policies, named locations, groups with their members and
owners, and the authorization policy.

Any other type shows a blocked step that says it has no recipe yet. Restore it [with an AI agent](./restore-coverage.mdx#restore-with-an-ai-agent), or see [Adding a restore recipe](#adding-a-restore-recipe).

## Restore from the console

`Show-MtBackup`, the [console browser](./index.mdx#browse-backups-in-the-console), restores what you pick on screen. It makes
the same plan as `New-MtRestorePlan` and runs it with `Invoke-MtRestore`, so everything below applies to it too.
Sign in first, then open it:

```powershell
Connect-Maester -Restore
Show-MtBackup
```

Pick what to put back on any screen:

| Key | Where | What it does |
| --- | --- | --- |
| `Space` | Browse (objects pane), Compare (changes) | Marks an object, or unmarks it. Mark as many as you like, of any types, to restore them together. |
| `p` | Browse, Compare, History | Chooses the **properties** to put back, such as `state` or `conditions.users.excludeUsers`, and marks the object with them. Compare and History offer the properties that changed; Browse offers the object's properties. |
| `r` | Browse, Compare, History | Restores the marked objects, or the one selected when none is marked. |

What an object goes back to depends on the screen:

- **Browse**: the object as it is in the backup you are browsing.
- **Compare**: the object as it was in the **From** backup, so a change between the two backups is undone. A changed
  object gets its old values back, and a removed one is brought back. An object added after the From backup would
  have to be deleted, which Maester's restore does not do for one object: it goes in an AI prompt instead (see below).
- **History**: the selected version.

One restore uses one backup, so marking an object from another backup starts a new selection.

`r` opens a review of what you picked. It says which tenant you are signed in to and, for each object, whether
Maester restores it. Two options match the command's switches: `d` recreates deleted objects the restored ones need
(`-IncludeDependencies`) and `m` removes members, owners and other related objects added since the backup
(`-RemoveAdded`). Then:

1. `Enter` makes the plan. It reads the tenant and changes nothing, and shows each step with its reason, the
   properties it changes and any warnings.
2. `Enter` again asks you to confirm, with the number of changes and the tenant. Press `y` to restore; any other key
   cancels.
3. The restore runs, reads each object back, and shows each step's result. The plan and its journal are saved in the
   store as for `New-MtRestorePlan`, so `Get-MtRestore -PlanId` shows them later and `Invoke-MtRestore -PlanId`
   continues a run that stopped.

If you are not signed in, or signed in to another tenant than the backup's, the review says so and does not plan.

### Restore only some properties

A plan with chosen properties writes only those, and leaves every other difference as the tenant has it. If someone
removed a user from a policy's exclusions and also changed its grant controls on purpose, you can put back only the
exclusion. The same works on the command line with `-Property`:

```powershell
New-MtRestorePlan -Type 'entra/conditional-access-policy' -Key '<policy id>' -Property 'conditions.users.excludeUsers'
```

- A property is a dotted path. A list, such as `excludeUsers`, is put back whole; choosing a block, such as
  `conditions`, puts back everything in it.
- For a nested property, the update sends its block as the tenant has it now with the chosen values from the backup,
  so nothing else in the block changes.
- Members, owners and other related objects are put back only when you choose them (`members`, `owners`).
- An object that was deleted is brought back whole, whatever properties you chose; the plan says so.
- When the restore reads the object back, it checks only the chosen properties.

### AI prompts for what Maester can't restore

For a type with no restore recipe, an object added after the backup, or a step the plan blocked or that failed, press
`a`. Maester writes a prompt to paste into your AI coding agent, such as Claude Code or GitHub Copilot. It names the
tenant, the backup store, the snapshot, each object with its key and the properties to put back, with the backed-up
values (and, from Compare, the values in the later backup) and the write API the [catalogue](./catalogue.md) suggests.
It tells the agent to use the `maester-restore-with-ai` skill (`Install-MtAgentSkill` installs it), to change only
what differs, and to show you the script and ask before anything writes to the tenant.

The prompt is copied to the clipboard where the terminal allows it (it sends OSC 52; press `y` to copy it again) and
saved in the store, in `restores/prompts/<time>-<id>.md`, so you can open it when the terminal does not copy. It holds
configuration values from your tenant, so paste it only into an agent you trust with them.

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
| `update` | Sends only the properties that differ (`Properties` lists them). With `-Property`, only the chosen ones (`Only` lists them). |
| `undelete` | Brings a deleted object back from the recycle bin with its original id. |
| `create` | Recreates a deleted object from the backup. It gets a new id. |
| `children` | Adds back members or owners that are missing. Those in the tenant but not in the backup are kept, unless you plan with `-RemoveAdded`, which removes them (an object always keeps one owner). |
| `remove` | Removes an object the tenant has and the backup does not. Only planned with `-RemoveAdded` and no `-Key` (see below). |
| `blocked` | Cannot run; `Reason` says why and what to do. |

The plan follows what each object depends on. A Conditional Access policy that names a deleted named location or
group needs it first, so the plan puts it first:

- If it is in the recycle bin, the plan brings it back with its id.
- If not, the plan recreates it only when you add `-IncludeDependencies`, and points the policy at the new id.
- To point the policy at an object that exists instead, map it: `-Map @{ '<id in the backup>' = '<id in the tenant>' }`.

### Undo what was added since the backup

Leave out `-Key` to restore every object of a type in the snapshot. Add `-RemoveAdded` and the plan also removes the
objects of that type that were made after the backup, when the type's recipe says how. For directory role assignments
this takes away roles someone was given since the backup:

```powershell
New-MtRestorePlan -Type 'entra/role-assignment-schedule' -RemoveAdded
```

The plan puts back permanent, direct role assignments that were removed and removes the ones that were added.
Assignments that come from a group, PIM activations and time-bound assignments are left alone. Read the `remove`
steps before you run the plan: an assignment made on purpose after the backup is removed too.

Two assignments are never removed, so a restore cannot lock anyone out:

- **Your own.** An assignment to the user you are signed in as, or to the app for an app-only connection, is kept.
  Sign in as someone else to remove it. If Maester cannot read who is signed in, it removes no assignments.
- **The last Global Administrator.** When every permanent, direct Global Administrator assignment was added since the
  backup, one is kept. Assignments from a group or a PIM activation do not count, because they can end on their own.

Both are checked again when the plan runs, on the tenant as it is then.

Nothing is removed when the snapshot did not read the whole type (the backup skipped it, failed or read part of it),
because then everything in the tenant would look added. The plan shows a blocked step instead: back up the type again
and plan from that snapshot. When you run a plan, Maester checks again that each removal is of an object the backup
does not hold, so a plan edited after it was made cannot remove something the backup has.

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
| `createPath` | Where a create is posted when it is not `listPath`: a role assignment schedule is read from `roleAssignmentSchedules` and made at `roleAssignments`. |
| `remove` | `path`, with `{id}`, that removes an object the tenant has and the backup does not, when a whole type is planned with `-RemoveAdded`. Leave it out for types that are never removed. `keepCaller` names the property that holds who the object grants (a role assignment's `principalId`): an object for the identity running the restore is kept. `keepLast` lists kinds of object the tenant always keeps one of, each a `label` and a `where` of property values, such as `{ "label": "Global Administrator", "where": { "roleDefinitionId": "62e90394-69f5-4237-9190-012177145e10", "directoryScopeId": "/" } }`. |
| `singleton` | One object per tenant, updated at `itemPath`. |
| `updateMethod` | `PATCH` (the default) sends only what differs; `PUT` sends the whole object, for APIs that replace it on update (settings catalog policies, the admin consent request policy). |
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
| `collections` | Relationships written as one whole list in one request, such as an Intune policy's assignments (`POST {id}/assign`): the `property`, the `path` with `{id}`, the `method`, the `bodyProperty` that holds the list, and `createInBody` when Graph needs the list inside the create body (a compliance policy's actions). |
| `blockWhen` | A property value that means the object cannot be restored, with the reason shown. The property can be a dotted path, such as `scheduleInfo.expiration.type`. A string value is written JSON-encoded, such as `"\"builtIn\""`. |
| `undelete` | The recycle bin paths, and `delegatedOnly` when Graph allows it only for a signed-in admin. |
| `rateLimitPerSecond`, `risk`, `notes` | How fast writes may go, how careful to be, and what a reviewer should know. |
| `eval` | How the [live evals](#live-restore-evals) test the type: the test object to create and the change to make, `nameLength` when the service limits the test object's name, and `parent` when the test object needs one of another type first (an Exchange rule's policy). |
| `credits` | Who wrote, tested and fixed the recipe, by GitHub login. See [Credits](#credits). |

The engine checks every recipe when it loads.

### Credits

Every recipe that ships with Maester names the people who made it work, and maester.dev thanks them: on the
[contributors page](/contributors) (with the product they helped, such as Intune), on their profile page and on the
[restore coverage page](./restore-coverage.mdx). `New-MtRestorePlan` names them too, each time someone restores with
their recipe.

```json
"credits": {
  "author": "octocat",
  "contributors": ["hubot"],
  "testedBy": [ { "github": "mona-lisa", "date": "2027-01-12", "maester": "3.1.0", "auth": "AppOnly", "evals": ["L1", "L2", "L3", "L5"] } ],
  "fixedBy": [ { "github": "hubot", "issue": 3301 } ],
  "reportedBy": [ { "github": "octocat", "issue": 3301 } ]
}
```

| Field | Who |
| --- | --- |
| `author` | Wrote the recipe. Required for a recipe that ships with Maester. `New-MtRestoreRecipe -Author` fills it in. |
| `contributors` | Improved it. |
| `testedBy` | Ran its [live evals](#live-restore-evals) in their own test tenant and saw them pass. `Invoke-MtRestoreEval -GitHubLogin` ends `eval-report.md` with the entry to add. |
| `fixedBy` | Fixed a restore of the type that did not work, with the issue or pull request. |
| `reportedBy` | Reported a restore of the type that did not work, where the report led to a fix. |

Testing counts as much as writing: a recipe is trusted once someone has run it against a real tenant. You don't need
to open a pull request to be credited as a tester: run the live evals, then open a
[restore test report](https://github.com/maester365/maester/issues/new?template=4-restore-test-report.yml) with the
report, and a maintainer adds you.

### Exchange Online, Microsoft Purview, Teams and SharePoint types

Exchange Online, Security & Compliance, Teams and SharePoint settings are written with their admin cmdlets (`Set-`, `New-`), sent over
the same REST API Maester reads them with, so no PowerShell module is needed. A recipe for one of these types sets
`kind` to `cmdlet` and uses these fields in place of the Graph paths:

| Field | What it says |
| --- | --- |
| `kind`, `endpoint` | `cmdlet`, and `exchange` (Exchange Online), `compliance` (Security & Compliance) or `teams` (Microsoft Teams policies, written through the Teams configuration API the MicrosoftTeams module uses: `New-` posts, `Set-` patches, `Remove-` deletes) or `sharepoint` (SharePoint tenant settings: `Set-PnPTenant` patches `_api/SPO.Tenant` on the SharePoint admin host). A type with one object per tenant sets `singleton` and only updates. |
| `commands` | The cmdlets that `get`, `update`, `create` and `remove` the object, such as `Set-HostedContentFilterPolicy`. |
| `identityParameter`, `nameParameter` | The parameter that names the object in an update (default `Identity`) and in a create (default `Name`). A new object is known by its name. |
| `writable` | The update cmdlet's parameters. Only these properties are compared and written; everything else the read returns is ignored. |
| `createParameters` | The parameters the create cmdlet takes, when it takes fewer than the update cmdlet (`New-RemoteDomain` takes only `Name` and `DomainName`). A recreate sends these to `New-`, then the rest to `Set-` on the new object. |
| `state` | An on/off state the update cmdlet cannot set, such as an Exchange rule's `State`: the `property`, its `enabled` and `disabled` values, the `enable` and `disable` cmdlets that set it, and the create cmdlet's `createParameter` switch (default `Enabled`). |
| `omitWhen` | A property value the create or update cmdlet refuses, with the reason, such as an anti-spam policy's `IntraOrgFilterState` of `Default`. The value is left out of the write and is not reported as a difference. Values are JSON-encoded, like `blockWhen`. |

A rule belongs to a policy, which it names in a property: declare it in `dependsOn`, and the plan checks the policy
before it writes the rule. Its eval sets `parent` to the policy's type, so the eval first creates a test policy with
that type's own eval, puts its name wherever the rule's create body says `{parent}`, and removes it afterwards.

`permissions` names the role the app needs, such as `Exchange.ManageAsApp`. Children, collections and undelete are
not supported for these types: a rule that belongs to a policy is a type of its own. To add one:

1. Start a draft from the catalogue entry: `New-MtRestoreRecipe -Type <type>` writes
   `./restore-recipes/<service>/<type>/recipe.json` with the Graph paths, a guess at the write permissions, the
   properties it knows are read-only and an `eval` section. Check every field against the Graph documentation its
   `notes` link to, and compare it with the closest recipe that ships with Maester.
2. Make the restore commands load it: put the folder in the `MAESTER_RESTORE_RECIPE_PATH` environment variable
   (several folders are separated like `PATH`). A recipe there replaces the shipped one for the same type, with a
   warning.

   ```powershell
   $env:MAESTER_RESTORE_RECIPE_PATH = (Resolve-Path ./restore-recipes).Path
   ```

3. Run the [live evals](#live-restore-evals) in a test tenant with `-GenerateMockData`, and fix the recipe until
   they pass.
4. Open a pull request to maester365/maester with the recipe in `powershell/assets/backup/restore/<service>/<type>/`,
   the scenarios the run wrote in `powershell/tests/fixtures/restore/<service>/<type>/` and its `eval-report.md`.
   [Restore coverage](./restore-coverage.mdx) shows the new recipe as soon as the site is built from `main`: the page
   is generated from the recipes, with no edit of its own.

### With an AI agent

The `maester-restore-recipe` skill walks an AI agent, such as Claude Code, GitHub Copilot or Codex, through the
same steps: it checks that you are signed in to a test tenant, drafts and reviews the recipe, runs the evals,
fixes what fails and prepares the pull request, and asks you before every write to the tenant and before it opens
the pull request.

```powershell
Install-MtAgentSkill            # ~/.claude/skills, read by Claude Code and GitHub Copilot
Install-MtAgentSkill -Agent Agents -Scope Project   # ./.agents/skills of the current repository
```

Then ask your agent, for example, "write a Maester restore recipe for entra/administrative-unit and test it in my
test tenant". When a restore plan blocks a type because it has no recipe, the message names the skill too.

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
| R14 Added since the backup | A whole type planned with `-RemoveAdded` removes the objects made after the backup, except those its `blockWhen` rules out; without the switch they are kept. |

A recipe needs scenarios for R1, R2 and R7, plus R3 when it can create or undelete, R4 when it has children or collections and R5
when it has `dependsOn`. A unit test fails a recipe that lacks one. R10 (bodies that match ones Graph accepted) comes from the
`live-*` scenarios a [live eval](#live-restore-evals) run writes; only a write with a 2xx status there shows Graph
accepted its body. R9 (refusing a property or `@odata.type` the recipe
has not seen) waits for later work.

A scenario is a folder, `powershell/tests/fixtures/restore/<service>/<type>/<scenario>/`, named after its eval
(`r2-one-property`), with fake ids that start `fa4efa4e` and fake domains:

| File | What it holds |
| --- | --- |
| `scenario.json` | `eval`, `description`, the connection (`context.tenantId`), the `targets` to restore, `options` (`includeDependencies`, `removeAdded`, `map`) and `apply` (run the plan, or only plan it). |
| `backup.json` | The objects as backed up: `type`, `key` and `object`, as Graph returns them. |
| `live.json` | The tenant before the restore: `objects`, `deleted` (in the recycle bin) and `faults`, each a `method`, a regular expression over the `path`, a `status`, an optional error `body` and how many `times` (0 for every request). |
| `expected-plan.json` | The plan's steps in order (`type`, `key`, `action`) and each step's `status` after the run. |
| `expected-requests.json` | The writes the run sends, in order: `method`, `path` (without the API version), Graph's `status` and the `body`. |
| `expected-after.json` | Optional: properties objects must have afterwards, or `"deleted": true`. |

Run them with `./powershell/tests/pester.ps1 -Include 'RestoreScenarios*'`. To write the expected files of a new
scenario, set `MAESTER_RESTORE_EVAL_DUMP` to a folder and run them: each scenario writes what it planned, sent and
got there. Read it, check it is what Graph should get, and save it as the scenario's `expected-*.json`.

## Live restore evals

`Invoke-MtRestoreEval` tests recipes against real Microsoft Graph, in a test tenant. For each type it creates its own
test object, named `MaesterRestoreEval-<type>-<run>`, backs it up into a store of its own, then changes, deletes and
restores it with `New-MtRestorePlan` and `Invoke-MtRestore`, the same code a real restore runs:

| Eval | What it checks |
| --- | --- |
| L1 Round trip, update | The recipe's `eval.change`, made after the backup, is put back, and the object reads back equal to the backup. |
| L2 Round trip, undelete and recreate | The deleted object comes back from the recycle bin with its id; deleted for good, it is recreated with a new id and reads back equal. |
| L3 Idempotent | After each restore, a second plan writes nothing, also after a recreate. |
| L4 Children | A user added to `eval.child` before the backup and removed after it is added back. |
| L5 Clean up | Every test object is deleted and emptied from the recycle bin, and every other object of the type has the same catalogue properties as before the run (as the type's list returns them; children such as members are not compared). |

```powershell
Connect-Maester -Restore
Invoke-MtRestoreEval -Type entra/group -TenantId <test tenant id> -TestTenant -GenerateMockData
```

It writes only to objects it created. It refuses to delete an object whose name does not start with
`MaesterRestoreEval-`, removes test objects an earlier run left behind before it starts (only a run whose name shows it started more than two
hours ago, as a newer one may be someone else's run in progress in a shared test tenant), and refuses a plan that
would send a value the recipe's `eval.never` forbids. Conditional Access test policies are created disabled, for no
user and no app, and are only switched to report-only. `-TestTenant` and the id of the connected tenant are required.
A singleton, such as the authorization policy, has no object of its own to test and is skipped; its offline evals
cover it. L5 checks the test objects this run created, in the tenant and in the recycle bin; it also reports a change
another admin made during the run to the catalogue properties of another object of the type (not to its children).

Graph's directory answers lag after a write: a read can still show the old state, or miss an object that is there.
The eval reads until three reads in a row agree before it judges a step, and waits up to two minutes for a deleted
object to show in the recycle bin, or to leave it.

A tenant that protects Conditional Access changes with an authentication context (a protected action) refuses them
from an app with 401 `insufficient_claims`, and the eval stops for Conditional Access policies. Emptying a Conditional
Access policy or a named location from the recycle bin is allowed only to a signed-in admin (403 "CDT token is
required"), so an app-only run skips the recreate and leaves the disabled test object in the recycle bin; Graph empties
it after 30 days, or delete it in the Entra admin center. Run the eval signed in as an admin to test those steps.

A recipe's `eval` section:

| Field | What it says |
| --- | --- |
| `create` | The test object's body. Its `displayName` starts with `{name}`, the test object's name; `{nickname}` is the same with letters and digits only. |
| `change` | The PATCH body the eval sends after the backup. |
| `child` | A child property (such as `members`) the eval adds a user to before the backup and removes after it. |
| `purgePath` | The path that deletes the object from the recycle bin for good, such as `/directory/deletedItems/{id}`. |
| `never` | Values the test object must never hold: `property`, `value` and the `reason`. |

### Mock data from the run

With `-GenerateMockData`, each restore of the run is written as an offline scenario under
`<OutputPath>/<run>/scenarios/<service>/<type>/live-<eval>-<what>/`, with every write the restore sent and the status
Graph answered as `expected-requests.json` (a refused write keeps its error status). Every id becomes a fake one that
starts `fa4efa4e`, the tenant's domains, any other email address and any onmicrosoft.com domain become fake
`contoso` ones, and the test object's name a Contoso one; a scenario where anything still looks real is not
written. Each scenario is then replayed against the emulated tenant, and `eval-report.md` says whether it agrees
with what Graph did. Read the files, copy the scenarios into `powershell/tests/fixtures/restore/`, and paste
`eval-report.md` into your pull request. The report holds the Maester version, the sign-in type, the tenant's
licences by SKU and each eval's result, never the tenant's name or id.
