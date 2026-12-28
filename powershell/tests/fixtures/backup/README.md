# Backup fixtures

- `catalogue/`: catalogue entries the Backup-MtTenant unit tests read.
- `catalogue-rest/`: copies of the Azure, Fabric and Power Platform entries (and one Graph entry) the REST reader's unit
  tests read (`Backup.Rest.Tests.ps1`).
- `New-BackupFixtureStore.ps1`: writes a Maester Backup store with 14 daily backups (1 to 14 December 2026) of a
  made-up tenant, `c0a7e1f2-5b6d-4e8a-9f10-2b3c4d5e6f70`, with the engine (`[Maester.Engine.Backup.MtBackupStore]`).
  Objects change from day to day and six types are gaps in every backup (forbidden or not licensed), so every backup
  is partial. Nothing reaches a tenant.
- `expected.json`: what that store holds and what the engine reads from it. Tools that read a store (Get-MtBackup,
  Compare-MtBackup, the console browser, Maester Desktop) test against this file.
- `Get-BackupFixtureResult.ps1`: reads a store with the engine and returns what `expected.json` holds.
- `Update-BackupFixtureExpected.ps1`: builds the store in a temporary folder and writes `expected.json`.

## Deterministic

The dates and IDs are fixed, and each type's API version, path and volatile properties are pinned in the script
rather than read from the catalogue. The same script gives the same snapshot IDs, object SHA-256 values and content
hashes on every machine and in every time zone. `BackupFixture.Tests.ps1` builds the store and fails when anything in it
differs from `expected.json`.

## The tenant's changes

Days count from 0 (1 December). The changes between consecutive days are in `expected.json` under `changes`; the ones
a test names:

| Day | Change |
| --- | --- |
| 1 | Global Secure Access forwarding profile enabled |
| 2 | SMS sign-in disabled |
| 3 | BY added to the Blocked countries named location |
| 4 | Require compliant device for admins: report-only to enabled |
| 5 | Edge security baseline configuration policy added; macOS firewall required |
| 6 | Require phishing-resistant MFA for admins added (report-only) |
| 7 | Edge baseline assigned to the pilot group; cross-tenant inbound MFA trusted |
| 8 | Old Melbourne office named location removed; iOS app PIN length 6 to 4 |
| 9 | A contractor excluded from Require MFA for all users |
| 10 | Registration campaign snooze 1 to 3 days; Defender PUA protection changed |
| 11 | Windows compliance minimum OS version lowered |
| 12 | Require MFA for all users turned to report-only (`state`: `enabledForReportingButNotEnforced`) |
| 13 | SharePoint sharing widened to external users and guests |

The compliance policies' `version` goes up every day, as Intune raises it on every write. It is volatile (as in the catalogue), so
a compliance policy shows as changed only on the days its settings change (5 and 11): the daily bump tests that volatile
properties are left out of the comparison.

## expected.json

- `snapshots`: per backup, oldest first: `day`, `snapshotId`, `status`, `types` (not skipped), `objectCount`,
  `objectsByType`, `gaps` (`type`, `reason`) and `objects` (`type`, `key`, `name`, `sha256`, `contentHash`).
- `changes`: per pair of consecutive days: `fromDay`, `toDay`, `from`, `to` and the changes `MtBackupDiff.Compare`
  reports (`type`, `key`, `name`, `change`, `paths`).
- `histories`: per object: its versions as `MtBackupHistory.GetHistory` gives them (`version`, `contentHash`,
  `firstSnapshotId`, `lastSnapshotId`, `snapshotCount`, `change`, `paths`, `removedInSnapshotId`) and `blame`, the
  line blame of its newest version from `MtBackupHistory.Blame`, one `[version, text]` pair per line.

After changing the fixture, or the engine's comparison, history or blame, run `./Update-BackupFixtureExpected.ps1`
and review the diff of `expected.json`.
