---
title: Send a report securely
description: Lock a Maester report, and a backup of the tenant's configuration, so that only the consultant you send it to can open it.
since: '3.1'
sidebar:
  label: Send it securely
  order: 3
---

# Send a report securely

A Maester report lists the weak points of your tenant, so it should not travel as a plain attachment. Maester can lock
the report, and a [backup](../backup/index.mdx) of the tenant's configuration, into one encrypted `.maester` file. Only the person you
made it for can open it, in Maester Pro, until it expires. Everything happens on your computer: you choose how to send the file,
by email, Teams or any other way.

## How it works

1. **The consultant makes a share code** in Maester Pro (**Secure share**, **Open a report**) and sends it to you. It starts with
   `MSHARE1-`. The code can only lock files, not open them, so a normal message is fine.
2. **You check the safety number.** Maester shows who the code is for and a twelve-digit number. Read it to the
   consultant, on a call for example. The same number on both sides means nobody swapped the code on the way.
3. **You lock the report** with one of the commands below and send the file.
4. **The consultant opens it** in Maester Pro. They see a check number beside the report; tell them the `CheckNumber` you got, on a
   call for example. Anyone who has the share code can lock a file for the consultant, so a matching number is what shows that the file
   came from you.

Maester Pro stops opening the file when it expires. The expiry is kept by Maester Pro, not by the encryption: it limits how long the
consultant can view the report, and doesn't protect it from a consultant you don't trust.

## Run, back up and lock in one go

```powershell
Connect-Maester
Invoke-Maester -Backup -BackupAll -ShareCode 'MSHARE1-...'
```

This runs the tests, [backs up the tenant](../backup/index.mdx) and writes the locked file next to the HTML report. The code is checked before
the tests start. Leave out `-Backup` to lock the report alone.

| Parameter | What it does |
| --- | --- |
| `-ShareCode` | Locks the HTML report, and the backup of this run with `-Backup`, to this code. |
| `-ShareExpiresInDays` | How long the file can be opened, from 1 to 90 days. Default: 30. |
| `-ShareUsersAndDevices` | What happens to the backup's users and devices: `Exclude` (default), `Redact` or `Include`. |

With `-PassThru`, the results have a `LockedReport` property with the file's `Path` and `CheckNumber`.

## Lock a report you already have

```powershell
# The report alone
Protect-MtReport -Path ./test-results/TestResults-2027-01-05-091500.html -ShareCode 'MSHARE1-...'

# The report and the tenant's latest backup
Protect-MtReport -Path ./test-results/TestResults-2027-01-05-091500.html -ShareCode 'MSHARE1-...' -BackupPath ./maester-backup
```

The command asks before it locks. Add `-Confirm:$false` in a script. The backup is the latest one of the report's tenant. A
backup that left out types which another one has is passed over; name one with `-SnapshotId` to use it anyway.

## Users and devices

| Choice | What the consultant gets |
| --- | --- |
| `Exclude` (default) | Every setting, and no list of users or devices. |
| `Redact` | Users and devices too, with their settings but without their names and contact details. |
| `Include` | The backup as it is. |

With `Exclude` and `Redact`, people are also replaced in every other object: names, sign-in names, email addresses, phone
numbers and device names become `User 12` or `Device 3`, the same in every object. Some things stay readable:

- **Object IDs**, so that you can look up whom the consultant asks about.
- **Group and app names, and group email addresses.**
- **A name that isn't a user's full name**, such as a first name alone in a policy's description, and a name of a single word.
- **Names of users and devices that the backup doesn't have.** Maester finds names by the users and devices in the backup. A backup
  of the configuration only, or of cloud users only, doesn't have them all, and Maester warns you. Use `-BackupAll`, or
  `Backup-MtTenant -All`, to have them found.
- **Phone numbers without a country code** in a description.

These choices are about the backup. To leave people's names out of the report too, run `Invoke-Maester` with
`-RedactUserIdentity HtmlOnly`.
